import Foundation
import CoreServices

let args = CommandLine.arguments
guard args.count == 2 else {
    FileHandle.standardError.write("usage: open-with-probe <file>\n".data(using: .utf8)!)
    exit(2)
}

let fileURL = URL(fileURLWithPath: args[1]) as CFURL
let bundleID = "com.hexpad.Hexpad"

var paths: [String] = []
if let urls = LSCopyApplicationURLsForURL(fileURL, .all)?.takeRetainedValue() as? [URL] {
    for url in urls {
        if Bundle(url: url)?.bundleIdentifier == bundleID {
            paths.append(url.path)
        }
    }
}

for path in paths.sorted() {
    print(path)
}
exit(0)
