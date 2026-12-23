import Darwin
import Foundation

/// A process and everything it started, including processes that left its process group.
struct ProcessFamily {
    private struct Member: Hashable {
        let pid: pid_t
        /// Tells a process apart from a later one that got the same ID.
        let started: Double
    }

    private let members: Set<Member>

    static func members(of root: pid_t) -> ProcessFamily {
        let all = running()
        var pids: Set<pid_t> = [root]
        var grew = true
        while grew {
            let next = all.filter { pids.contains($0.parent) || getsid($0.member.pid) == root }.map(\.member.pid)
            grew = !pids.isSuperset(of: next)
            pids.formUnion(next)
        }
        return ProcessFamily(members: Set(all.map(\.member).filter { pids.contains($0.pid) }))
    }

    func union(_ other: ProcessFamily) -> ProcessFamily { ProcessFamily(members: members.union(other.members)) }

    var isAlive: Bool { !remaining.isEmpty }

    func send(_ signal: Int32) {
        for member in remaining { kill(member.pid, signal) }
    }

    private var remaining: Set<Member> {
        members.intersection(Self.running().map(\.member))
    }

    private static func running() -> [(member: Member, parent: pid_t)] {
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        var size = 0
        guard sysctl(&name, 4, nil, &size, nil, 0) == 0 else { return [] }
        // Leave room for processes that start between the two calls.
        size += 64 * MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&name, 4, &list, &size, nil, 0) == 0 else { return [] }
        return list.prefix(size / MemoryLayout<kinfo_proc>.stride).compactMap { info in
            // A zombie has already ended and only waits for its parent.
            guard Int32(info.kp_proc.p_stat) != SZOMB else { return nil }
            let time = info.kp_proc.p_un.__p_starttime
            let started = Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
            return (Member(pid: info.kp_proc.p_pid, started: started), info.kp_eproc.e_ppid)
        }
    }
}
