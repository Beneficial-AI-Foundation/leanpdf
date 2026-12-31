// Test only (task 30.16a): looks at a running program from outside, for SRC/NATIVE/macos/gtk/native.sh.
//   window wait PID SECONDS   waits for a window of the process; prints its number and size
//   window scroll PID         sends twelve wheel events to the process, in the middle of its window
//   window title PID          prints the title of its window, if macOS tells it (it may want a permission)
//   window quit PID           asks it to quit, as the Dock does
// None of these asks the user for a permission. macOS may drop the wheel events for want of one.
import AppKit

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

func windowOf(_ pid: pid_t) -> (Int, CGRect)? {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let all = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    for w in all {
        guard let owner = w[kCGWindowOwnerPID as String] as? Int, owner == Int(pid),
              let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
              let number = w[kCGWindowNumber as String] as? Int,
              let bounds = w[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
        return (number, rect)
    }
    return nil
}

let args = CommandLine.arguments
guard args.count >= 3, let pid = pid_t(args[2]) else { fail("usage: window wait|scroll|title|quit PID [SECONDS]") }
switch args[1] {
case "wait":
    let end = Date().addingTimeInterval(Double(args.count > 3 ? args[3] : "30") ?? 30)
    while Date() < end {
        if let (number, r) = windowOf(pid) {
            print("\(number) \(Int(r.width))x\(Int(r.height)) at \(Int(r.minX)),\(Int(r.minY))")
            exit(0)
        }
        usleep(100_000)
    }
    fail("no window of process \(pid)")
case "scroll":
    guard let (_, r) = windowOf(pid) else { fail("no window of process \(pid)") }
    for _ in 0..<12 {
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -60, wheel2: 0, wheel3: 0)
        else { fail("no wheel event") }
        e.location = CGPoint(x: r.midX, y: r.midY)
        e.postToPid(pid)
        usleep(30_000)
    }
case "title":
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let mine = all.filter { $0[kCGWindowOwnerPID as String] as? Int == Int(pid) && $0[kCGWindowLayer as String] as? Int == 0 }
    guard let name = mine.compactMap({ $0[kCGWindowName as String] as? String }).first else { fail("macOS does not tell the title") }
    print(name)
case "quit":
    guard let app = NSRunningApplication(processIdentifier: pid) else { fail("process \(pid) is no application") }
    print("policy \(app.activationPolicy.rawValue), active \(app.isActive), bundle \(app.bundleIdentifier ?? "none")")
    // The viewer answers "not now" to AppKit and closes by itself, so the result of the call says nothing.
    _ = app.terminate()
default:
    fail("unknown command \(args[1])")
}
