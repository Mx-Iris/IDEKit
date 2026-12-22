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

    @MainActor
    @Test("InMemoryFilterFieldStateStore persists per group and notifies observers of matching group only")
    func inMemoryFilterFieldStateStoreWorks() {
        let store = InMemoryFilterFieldStateStore()
        var notifiedCount = 0
        let token = store.observeExternalStateChanges(forGroup: "symbols") {
            notifiedCount += 1
        }
        defer { _ = token }

        let payload = Data([1, 2, 3])
        store.setFilterFieldState(payload, forGroup: "other")
        #expect(notifiedCount == 0)

        store.setFilterFieldState(payload, forGroup: "symbols")
        #expect(notifiedCount == 1)
        #expect(store.filterFieldState(forGroup: "symbols") == payload)

        token.invalidate()
        store.setFilterFieldState(Data([4, 5]), forGroup: "symbols")
        #expect(notifiedCount == 1)
    }
}
