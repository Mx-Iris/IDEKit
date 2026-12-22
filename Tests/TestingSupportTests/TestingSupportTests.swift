import AppKit
import Testing
@testable import TestingSupport

@Suite("TestingSupport")
struct TestingSupportTests {
    @MainActor
    @Test("TestWindowHost installs and lays out hosted view cleanly")
    func testWindowHostLaysOutView() {
        let host = TestWindowHost(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320))
        defer { host.tearDown() }

        let containerView = NSView()
        host.host(containerView)

        #expect(containerView.window === host.window)
        #expect(containerView.bounds.width == 480)
    }
}
