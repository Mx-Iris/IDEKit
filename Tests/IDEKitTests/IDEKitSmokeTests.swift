import IDEKit
import Testing

@Suite("IDEKit Smoke")
struct IDEKitSmokeTests {
    @Test("IDEKit re-exports IDEKitCore and reports AppleInternal trait state")
    func umbrellaReexportsCore() {
        #expect(IDEKitCoreModule.isPlatformIndependentCore)
        #if AppleInternal
        #expect(IDEKitModule.usesAppleInternal)
        #else
        #expect(!IDEKitModule.usesAppleInternal)
        #endif
    }
}
