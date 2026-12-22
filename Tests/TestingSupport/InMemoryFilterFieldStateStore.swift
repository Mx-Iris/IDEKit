import Foundation
import IDEKit

/// Pure in-memory `FilterFieldStateStoring` test double avoiding `UserDefaults` cross-test leakage.
@MainActor
package final class InMemoryFilterFieldStateStore: FilterFieldStateStoring {
    private nonisolated static let didChangeNotification = Notification.Name("IDEKit.InMemoryFilterFieldStateStoreDidChange")
    private nonisolated static let groupKey = "groupIdentifier"

    private var statesByGroup: [String: Data] = [:]
    private let notificationCenter = NotificationCenter()
    package private(set) var deliveredNotificationCount = 0

    package init() {}

    package func filterFieldState(forGroup groupIdentifier: String) -> Data? {
        statesByGroup[groupIdentifier]
    }

    package func setFilterFieldState(_ state: Data?, forGroup groupIdentifier: String) {
        statesByGroup[groupIdentifier] = state
        notificationCenter.post(
            name: Self.didChangeNotification,
            object: self,
            userInfo: [Self.groupKey: groupIdentifier]
        )
    }

    package func observeExternalStateChanges(
        forGroup groupIdentifier: String,
        handler: @escaping @MainActor () -> Void
    ) -> FilterFieldStateObservation {
        let observer = notificationCenter.addObserver(
            forName: Self.didChangeNotification,
            object: self,
            queue: .main
        ) { [weak self] notification in
            guard let changedGroup = notification.userInfo?[Self.groupKey] as? String,
                  changedGroup == groupIdentifier
            else { return }
            MainActor.assumeIsolated {
                self?.deliveredNotificationCount += 1
                handler()
            }
        }
        return FilterFieldStateObservation(notificationCenter: notificationCenter, observer: observer)
    }
}
