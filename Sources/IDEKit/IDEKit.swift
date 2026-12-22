@_exported import IDEKitCore

/// Runtime build capabilities of `IDEKit`.
public enum IDEKitModule {
    /// Whether `IDEKit` was compiled with the `AppleInternal` trait enabled.
    #if AppleInternal
    public static let usesAppleInternal: Bool = true
    #else
    public static let usesAppleInternal: Bool = false
    #endif
}
