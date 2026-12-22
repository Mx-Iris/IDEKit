import IDEKitCore
import Testing

@Suite("IDEKitCore Smoke")
struct IDEKitCoreSmokeTests {
    @Test("IDEKitCore builds independently without AppKit")
    func coreBuildsIndependently() {
        #expect(IDEKitCoreModule.isPlatformIndependentCore)
    }
}
