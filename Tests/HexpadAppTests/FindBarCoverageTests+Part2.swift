import XCTest
import AppKit
import HexpadKit
@testable import Hexpad

extension FindBarCoverageTests {
    func testLiveSearchDebounceThresholdIsSharedAndLowered() {
        XCTAssertEqual(SearchBarTiming.debounceThreshold, 256 * 1024)

        XCTAssertFalse(SearchBarTiming.shouldDebounce(length: 256 * 1024),
                       "at the threshold still searches immediately")
        XCTAssertTrue(SearchBarTiming.shouldDebounce(length: 256 * 1024 + 1),
                      "above the threshold debounces")
    }
}
