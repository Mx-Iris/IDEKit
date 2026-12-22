import Foundation

/// Namespace metadata for `IDEKitCore`, the pure-Swift, AppKit-free state and algorithm layer
/// shared by desktop IDE applications.
public enum IDEKitCoreModule {
    /// Whether `IDEKitCore` is compiled without AppKit dependencies.
    public static let isPlatformIndependentCore: Bool = true
}
