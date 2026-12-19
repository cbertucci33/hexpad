import Foundation
import CoreGraphics

// Usage: window-probe <pid> [title-substring]
// Prints ONSCREEN-WINDOWS=<n>, MAIN-WINDOWS=<n>, TITLE-MATCH=<1|0|-1> and exits 0.
// TITLE-MATCH=-1 means window names were unavailable to this process (no Screen
// Recording permission), so the caller must not treat a missing title as failure.
// MAIN-WINDOWS counts normal-layer windows at least 800pt wide (Hexpad's
// MainWindow minSize is 800x500).

let args = CommandLine.arguments
guard args.count >= 2, let pid = Int32(args[1]) else {
    print("ONSCREEN-WINDOWS=0")
    print("MAIN-WINDOWS=0")
    print("TITLE-MATCH=0")
    exit(0)
}
let needle = args.count >= 3 ? args[2] : ""

var count = 0
var mainCount = 0
var namedCount = 0
var match = false

if let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] {
    for window in windows {
        guard let ownerPID = window[kCGWindowOwnerPID as String] as? NSNumber,
              ownerPID.int32Value == pid else {
            continue
        }
        let layer = window[kCGWindowLayer as String] as? Int ?? -1
        if layer != 0 { continue }
        count += 1
        if let name = window[kCGWindowName as String] as? String {
            namedCount += 1
            if !needle.isEmpty && name.contains(needle) { match = true }
        }
        if let bounds = window[kCGWindowBounds as String] as? [String: Any],
           let width = bounds["Width"] as? Double, width >= 800 {
            mainCount += 1
        }
    }
}

let titleMatch: Int
if match {
    titleMatch = 1
} else if namedCount == 0 {
    titleMatch = -1
} else {
    titleMatch = 0
}

print("ONSCREEN-WINDOWS=\(count)")
print("MAIN-WINDOWS=\(mainCount)")
print("TITLE-MATCH=\(titleMatch)")
exit(0)
