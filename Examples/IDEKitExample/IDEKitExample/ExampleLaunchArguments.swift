import Foundation

/// What the command line asked the app to show, so that a page can be opened in a known state
/// without a click:
///
///     open -n IDEKitExample.app --args -IDEKitExampleDemo navigationOverlay -IDEKitExampleState <state>
struct ExampleLaunchArguments {
    /// The `Demo.identifier` to open first. The catalog ignores one it does not know.
    let demoIdentifier: String?

    /// The state the first demo starts in. Each demo defines its own names and ignores the others.
    let stateName: String?

    /// The arguments of the running process, read from the arguments alone so that nothing stored in
    /// the app's preferences can stand in for them.
    static var current: ExampleLaunchArguments {
        ExampleLaunchArguments(argumentDomain: UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain))
    }

    init(argumentDomain: [String: Any]) {
        demoIdentifier = argumentDomain["IDEKitExampleDemo"] as? String
        stateName = argumentDomain["IDEKitExampleState"] as? String
    }
}
