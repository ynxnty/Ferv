import Darwin
import Domain
import Foundation

struct PseudoTerminalError: LocalizedError {
    let action: String
    let code: Int32
    var errorDescription: String? { "\(action): \(String(cString: strerror(code)))" }
}

/// Runs a process in its own session with a pseudo terminal as its controlling terminal.
final class PseudoTerminal: TerminalProcess, @unchecked Sendable {
    let events: AsyncStream<TerminalEvent>
    private let continuation: AsyncStream<TerminalEvent>.Continuation
    private let pid: pid_t
    private let master: Int32
    /// Everything that touches the mutable state or closes `master` runs here.
    private let queue = DispatchQueue(label: "ferv.pseudo-terminal")
    private let reader: DispatchSourceRead
    private let exitWatcher: DispatchSourceProcess
    private var pendingInput = Data()
    private var writer: DispatchSourceWrite?
    private var readerSuspended = false
    private var exited = false
    private var exitWaiters: [CheckedContinuation<Void, Never>] = []
    private let onExit: @Sendable () -> Void

    init(
        executable: String,
        arguments: [String],
        environment: [String: String],
        directory: String,
        size: TerminalSize,
        onExit: @escaping @Sendable () -> Void
    ) throws {
        var master: Int32 = -1
        var slave: Int32 = -1
        var window = Self.window(size)
        guard openpty(&master, &slave, nil, nil, &window) == 0 else {
            throw PseudoTerminalError(action: "openpty", code: errno)
        }
        defer { close(slave) }
        do {
            pid = try Self.spawn(
                executable: executable, arguments: arguments, environment: environment, directory: directory,
                terminal: String(cString: ptsname(master))
            )
        } catch {
            close(master)
            throw error
        }
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        _ = fcntl(master, F_SETFL, O_NONBLOCK)

        self.master = master
        self.onExit = onExit
        (events, continuation) = AsyncStream.makeStream(of: TerminalEvent.self)
        reader = DispatchSource.makeReadSource(fileDescriptor: master, queue: queue)
        exitWatcher = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)

        reader.setEventHandler { [self] in readAvailable() }
        reader.setCancelHandler { [master] in close(master) }
        exitWatcher.setEventHandler { [self] in checkExit() }
        reader.activate()
        exitWatcher.activate()
        // The process may have exited before the watcher was ready.
        queue.async { [self] in checkExit() }
    }

    func send(_ input: Data) {
        queue.async { [self] in
            guard !exited else { return }
            pendingInput.append(input)
            writePending()
        }
    }

    func resize(to size: TerminalSize) {
        queue.async { [self] in
            guard !exited else { return }
            var window = Self.window(size)
            _ = ioctl(master, TIOCSWINSZ, &window)
        }
    }

    func terminate() async {
        // Collected first: once a parent is gone, its children can no longer be traced back to it.
        let family = ProcessFamily.members(of: pid)
        for signal in [SIGHUP, SIGTERM] { family.send(signal) }
        for _ in 0..<20 where family.isAlive {
            try? await Task.sleep(for: .milliseconds(100))
        }
        // Killing takes effect a little later, and a process can start another one until then. Whoever comes next, such as
        // the removal of the worktree, relies on all of them being gone.
        for _ in 0..<100 {
            let rest = family.union(ProcessFamily.members(of: pid))
            guard rest.isAlive else { break }
            rest.send(SIGKILL)
            try? await Task.sleep(for: .milliseconds(20))
        }
        await withCheckedContinuation { waiter in
            queue.async { [self] in
                if exited { waiter.resume() } else { exitWaiters.append(waiter) }
            }
        }
    }

    // MARK: - On the queue

    private func readAvailable() {
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while !exited {
            let count = read(master, &buffer, buffer.count)
            if count > 0 {
                continuation.yield(.output(Data(buffer[0..<count])))
            } else {
                // Without a reader on the other end the source would fire forever; the exit watcher takes over.
                if count == 0 || (errno != EAGAIN && errno != EINTR), !readerSuspended {
                    readerSuspended = true
                    reader.suspend()
                }
                return
            }
        }
    }

    private func writePending() {
        while !pendingInput.isEmpty {
            let count = pendingInput.withUnsafeBytes { write(master, $0.baseAddress, $0.count) }
            if count > 0 {
                pendingInput.removeFirst(count)
            } else if errno == EAGAIN {
                if writer == nil {
                    let source = DispatchSource.makeWriteSource(fileDescriptor: master, queue: queue)
                    source.setEventHandler { [self] in writePending() }
                    source.activate()
                    writer = source
                }
                return
            } else if errno != EINTR {
                pendingInput.removeAll()
            }
        }
        writer?.cancel()
        writer = nil
    }

    private func checkExit() {
        guard !exited else { return }
        var status: Int32 = 0
        guard waitpid(pid, &status, WNOHANG) == pid else { return }
        readAvailable()
        exited = true
        let signal = status & 0x7F
        continuation.yield(.exit(signal == 0 ? .code((status >> 8) & 0xFF) : .signal(signal)))
        continuation.finish()
        writer?.cancel()
        writer = nil
        exitWatcher.cancel()
        reader.cancel()
        // A suspended source never runs its cancel handler, which closes the terminal.
        if readerSuspended { reader.resume() }
        onExit()
        exitWaiters.forEach { $0.resume() }
        exitWaiters = []
    }

    // MARK: - Spawning

    private static func window(_ size: TerminalSize) -> winsize {
        winsize(
            ws_row: UInt16(clamping: max(size.rows, 1)), ws_col: UInt16(clamping: max(size.columns, 1)),
            ws_xpixel: 0, ws_ypixel: 0
        )
    }

    private static func spawn(
        executable: String, arguments: [String], environment: [String: String], directory: String, terminal: String
    ) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        // Opening the terminal as the leader of a new session makes it the controlling terminal.
        posix_spawn_file_actions_addopen(&actions, 0, terminal, O_RDWR, 0)
        posix_spawn_file_actions_adddup2(&actions, 0, 1)
        posix_spawn_file_actions_adddup2(&actions, 0, 2)
        posix_spawn_file_actions_addchdir_np(&actions, directory)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var signals = sigset_t()
        sigfillset(&signals)
        posix_spawnattr_setsigdefault(&attributes, &signals)
        sigemptyset(&signals)
        posix_spawnattr_setsigmask(&attributes, &signals)
        posix_spawnattr_setflags(
            &attributes,
            Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK)
        )

        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }
        var pid: pid_t = 0
        let result = posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
        guard result == 0 else { throw PseudoTerminalError(action: executable, code: result) }
        return pid
    }
}
