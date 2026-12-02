import XCTest
@testable import PermissionGuide

final class GuidePlacementTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1728, height: 1080)

    func testSitsUnderTheAppListWithAGap() {
        let settings = CGRect(x: 400, y: 300, width: 715, height: 640)
        let frame = GuidePlacement.frame(below: settings, visible: screen)
        XCTAssertEqual(frame.minX, settings.minX + GuidePlacement.listLeadingInset)
        XCTAssertEqual(frame.maxX, settings.maxX - GuidePlacement.listTrailingInset)
        XCTAssertEqual(frame.maxY, settings.minY - GuidePlacement.gap)
        XCTAssertEqual(frame.height, GuidePlacement.height)
    }

    func testFloatsOverTheWindowsBottomEdgeWhenThereIsNoRoomBelow() {
        let settings = CGRect(x: 400, y: 40, width: 715, height: 900)
        let frame = GuidePlacement.frame(below: settings, visible: screen)
        XCTAssertEqual(frame.minY, settings.minY + 12)
    }

    func testANarrowWindowUsesItsFullWidth() {
        let settings = CGRect(x: 400, y: 300, width: 600, height: 640)
        let frame = GuidePlacement.frame(below: settings, visible: screen)
        XCTAssertEqual(frame.minX, settings.minX)
        XCTAssertEqual(frame.width, settings.width)
    }

    func testCloseButtonAreaIsTheTopTrailingCorner() {
        let bounds = CGRect(x: 0, y: 0, width: 444, height: GuidePlacement.height)
        let close = GuidePlacement.closeRect(in: bounds)
        XCTAssertTrue(close.contains(CGPoint(x: 430, y: 80)))
        XCTAssertFalse(close.contains(CGPoint(x: 430, y: 20)))  // below it: still a drag
        XCTAssertFalse(close.contains(CGPoint(x: 30, y: 80)))  // the icon: a drag
    }

    func testPaneURLsOpenTheirPrivacyLists() {
        XCTAssertEqual(PrivacyPane.inputMonitoring.url.absoluteString,
                       "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    }
}
