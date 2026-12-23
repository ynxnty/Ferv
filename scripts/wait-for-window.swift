// Exit 0 once the given process shows a window, or 1 after 30 seconds.
// Usage: swift scripts/wait-for-window.swift PID
import CoreGraphics
import Foundation

let pid = Int(CommandLine.arguments[1])!

for _ in 0..<60 {
    let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
    for window in windows where window[kCGWindowOwnerPID as String] as? Int == pid
        && window[kCGWindowLayer as String] as? Int == 0 {
        let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
        if let width = bounds["Width"], let height = bounds["Height"], width >= 1100, height >= 680 {
            print("Window shown: \(Int(width))x\(Int(height))")
            exit(0)
        }
    }
    Thread.sleep(forTimeInterval: 0.5)
}
print("error: no window from process \(pid)")
exit(1)
