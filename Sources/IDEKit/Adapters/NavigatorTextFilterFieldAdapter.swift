import AppKit
@preconcurrency import AppKitPlus
import os

/// Self-cancelling observation handle returned by
/// `FilterFieldStateStoring.observeExternalStateChanges(forGroup:handler:)`.
///
/// Automatically unregisters when deallocated or when `invalidate()` is called.
public final class FilterFieldStateObservation: @unchecked Sendable {
    private let invalidationHandlerLock: OSAllocatedUnfairLock<(@Sendable () -> Void)?>

    public init(onInvalidate: @escaping @Sendable () -> Void) {
        self.invalidationHandlerLock = OSAllocatedUnfairLock(initialState: onInvalidate)
    }

    /// Convenience handle removing `observer` from the exact `notificationCenter` that registered it.
    public convenience init(notificationCenter: NotificationCenter, observer: NSObjectProtocol) {
        let registration = NotificationRegistration(notificationCenter: notificationCenter, observer: observer)
        self.init {
            registration.removeObserver()
        }
    }

    public func invalidate() {
        let handler = invalidationHandlerLock.withLock { storedHandler -> (@Sendable () -> Void)? in
            let currentHandler = storedHandler
            storedHandler = nil
            return currentHandler
        }
        handler?()
    }

    deinit {
        invalidate()
    }

    private final class NotificationRegistration: @unchecked Sendable {
        let notificationCenter: NotificationCenter
        let observer: NSObjectProtocol

        init(notificationCenter: NotificationCenter, observer: NSObjectProtocol) {
            self.notificationCenter = notificationCenter
            self.observer = observer
        }

        func removeObserver() {
            notificationCenter.removeObserver(observer)
        }
    }
}

/// Persistence and cross-page change notification interface for `NavigatorTextFilterFieldAdapter`
/// recent filter lists, decoupling the adapter from any concrete settings container.
@MainActor
public protocol FilterFieldStateStoring: AnyObject {
    func filterFieldState(forGroup groupIdentifier: String) -> Data?
    func setFilterFieldState(_ state: Data?, forGroup groupIdentifier: String)
    func observeExternalStateChanges(
        forGroup groupIdentifier: String,
        handler: @escaping @MainActor () -> Void
    ) -> FilterFieldStateObservation
}

/// Default `UserDefaults`-backed implementation of `FilterFieldStateStoring`.
@MainActor
public final class UserDefaultsFilterFieldStateStore: FilterFieldStateStoring {
    public static let shared = UserDefaultsFilterFieldStateStore()

    private nonisolated static let stateDidChangeNotification = Notification.Name("IDEKit.UserDefaultsFilterFieldStateStoreDidChange")
    private nonisolated static let groupIdentifierUserInfoKey = "groupIdentifier"

    private let userDefaults: UserDefaults
    private let storageKey: String
    private let notificationCenter = NotificationCenter()
    package private(set) var deliveredNotificationCount = 0

    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "IDEKit.NavigatorFilterFieldStates"
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
    }

    public func filterFieldState(forGroup groupIdentifier: String) -> Data? {
        let dictionary = userDefaults.dictionary(forKey: storageKey) as? [String: Data]
        return dictionary?[groupIdentifier]
    }

    public func setFilterFieldState(_ state: Data?, forGroup groupIdentifier: String) {
        var dictionary = (userDefaults.dictionary(forKey: storageKey) as? [String: Data]) ?? [:]
        dictionary[groupIdentifier] = state
        userDefaults.set(dictionary, forKey: storageKey)
        notificationCenter.post(
            name: Self.stateDidChangeNotification,
            object: self,
            userInfo: [Self.groupIdentifierUserInfoKey: groupIdentifier]
        )
    }

    public func observeExternalStateChanges(
        forGroup groupIdentifier: String,
        handler: @escaping @MainActor () -> Void
    ) -> FilterFieldStateObservation {
        let observer = notificationCenter.addObserver(
            forName: Self.stateDidChangeNotification,
            object: self,
            queue: .main
        ) { [weak self] notification in
            guard let changedGroup = notification.userInfo?[Self.groupIdentifierUserInfoKey] as? String,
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

/// Closure-driven, zero-RxSwift adapter turning an `NSFilterTokenField` into an Xcode-style
/// navigator text filter field backed by `NavigatorTextFilter`.
@MainActor
public final class NavigatorTextFilterFieldAdapter: NSObject, NSFilterTokenFieldDelegate {
    package static let textTokenType = NSFilterTokenType(identifier: "text", title: "")

    package static let containsComparisonType = NSFilterTokenComparisonType(
        identifier: "contains",
        title: "Contains",
        exclusion: false
    )

    package static let doesNotContainComparisonType = NSFilterTokenComparisonType(
        identifier: "doesNotContain",
        title: "Does Not Contain",
        exclusion: true
    )

    package static let beginsWithComparisonType = NSFilterTokenComparisonType(
        identifier: "beginsWith",
        title: "Begins With",
        exclusion: false,
        valuePrefix: nil,
        valueSuffix: "\u{22EF}"
    )

    package static let endsWithComparisonType = NSFilterTokenComparisonType(
        identifier: "endsWith",
        title: "Ends With",
        exclusion: false,
        valuePrefix: "\u{22EF}",
        valueSuffix: nil
    )

    /// Deliberately excluded from `filterField.comparisonTypes` so wildcard pattern tokens cannot
    /// switch comparison mode via their pop-up menu.
    package static let likeComparisonType = NSFilterTokenComparisonType(
        identifier: "like",
        title: "Like",
        exclusion: false
    )

    private let filterField: NSFilterTokenField
    private let recentFiltersGroupIdentifier: String
    private let stateStore: any FilterFieldStateStoring

    private var lastStoreState: Data?
    private var lastFieldEncodedState: Data?
    private var lastEditingString = ""
    private var lastTokenTerms: [NavigatorTextFilter.Term] = []
    private var isTakingUpSavedState = false

    nonisolated(unsafe) private var menuActionObserver: NSObjectProtocol?
    private var externalStateObservation: FilterFieldStateObservation?

    public var onFilterChange: ((NavigatorTextFilter) -> Void)?

    public var currentFilter: NavigatorTextFilter {
        NavigatorTextFilter(
            terms: filterField.filterTokens.map(Self.term(for:)),
            typedText: filterField.editingString
        )
    }

    /// - Parameter endsTokensAtCommas: Pass `false` for fields filtering code lines where commas are
    ///   part of the text; Return, Tab, and paste still create tokens.
    public init(
        filterField: NSFilterTokenField,
        recentFiltersGroupIdentifier: String,
        stateStore: any FilterFieldStateStoring = UserDefaultsFilterFieldStateStore.shared,
        endsTokensAtCommas: Bool = true
    ) {
        self.filterField = filterField
        self.recentFiltersGroupIdentifier = recentFiltersGroupIdentifier
        self.stateStore = stateStore
        super.init()

        if !endsTokensAtCommas {
            filterField.tokenizingCharacterSet = CharacterSet()
        }
        filterField.tokenTypes = [Self.textTokenType]
        filterField.defaultTokenType = Self.textTokenType
        filterField.comparisonTypes = [
            Self.containsComparisonType,
            Self.doesNotContainComparisonType,
            Self.beginsWithComparisonType,
            Self.endsWithComparisonType,
        ]
        filterField.defaultComparisonType = Self.containsComparisonType
        filterField.operatorDisplayMode = .never
        filterField.recentFiltersEnabled = true
        filterField.delegate = self

        takeUpSavedState(stateStore.filterFieldState(forGroup: recentFiltersGroupIdentifier))

        // Clear Recents inside the filter icon menu empties recents without notifying the delegate.
        menuActionObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didSendActionNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleMenuDidSendAction()
            }
        }

        externalStateObservation = stateStore.observeExternalStateChanges(forGroup: recentFiltersGroupIdentifier) { [weak self] in
            self?.takeUpStateSavedElsewhere()
        }
    }

    deinit {
        if let menuActionObserver {
            NotificationCenter.default.removeObserver(menuActionObserver)
        }
    }

    public func clear() {
        filterField.filterTokens = []
    }

    // MARK: - NSFilterTokenFieldDelegate

    public func controlTextDidChange(_ notification: Notification) {
        guard !isTakingUpSavedState else { return }
        lastEditingString = filterField.editingString
        lastFieldEncodedState = filterField.encodedState
    }

    public func filterTokenFieldDidChangeFilter(_ tokenField: NSFilterTokenField) {
        guard !isTakingUpSavedState else { return }
        let updatedFilter = currentFilter
        onFilterChange?(updatedFilter)
        lastEditingString = updatedFilter.typedText
        guard updatedFilter.terms != lastTokenTerms else {
            lastFieldEncodedState = filterField.encodedState
            return
        }
        lastTokenTerms = updatedFilter.terms
        saveState()
    }

    public func filterTokenField(_ tokenField: NSFilterTokenField, tokensFor string: String) -> [NSFilterToken]? {
        NavigatorTextFilter.terms(parsing: string).map(Self.token(for:))
    }

    public func filterTokenField(_ tokenField: NSFilterTokenField, editingStringFor token: NSFilterToken) -> String? {
        NavigatorTextFilter.editingString(for: Self.term(for: token))
    }

    // MARK: - Token Conversion

    package static func token(for term: NavigatorTextFilter.Term) -> NSFilterToken {
        NSFilterToken(
            type: textTokenType,
            comparisonType: comparisonType(for: term.comparison),
            value: term.value
        )
    }

    package static func term(for token: NSFilterToken) -> NavigatorTextFilter.Term {
        NavigatorTextFilter.Term(
            comparison: comparison(for: token.comparisonType),
            value: token.value
        )
    }

    private static func comparisonType(for comparison: NavigatorTextFilter.Comparison) -> NSFilterTokenComparisonType {
        switch comparison {
        case .contains: containsComparisonType
        case .doesNotContain: doesNotContainComparisonType
        case .beginsWith: beginsWithComparisonType
        case .endsWith: endsWithComparisonType
        case .like: likeComparisonType
        }
    }

    private static func comparison(for comparisonType: NSFilterTokenComparisonType?) -> NavigatorTextFilter.Comparison {
        guard let comparisonType else { return .contains }
        switch comparisonType.identifier {
        case containsComparisonType.identifier: return .contains
        case doesNotContainComparisonType.identifier: return .doesNotContain
        case beginsWithComparisonType.identifier: return .beginsWith
        case endsWithComparisonType.identifier: return .endsWith
        case likeComparisonType.identifier: return .like
        default: return comparisonType.isExclusion ? .doesNotContain : .contains
        }
    }

    // MARK: - Recent Filters Sync

    private func handleMenuDidSendAction() {
        let currentEditingString = filterField.editingString
        if currentEditingString != lastEditingString {
            // Free-text editing changed `encodedState` without changing recent filters; refresh the
            // local baseline instead of writing stale recents over the shared store.
            lastEditingString = currentEditingString
            lastFieldEncodedState = filterField.encodedState
            return
        }
        saveState()
    }

    private func saveState() {
        let encodedState = filterField.encodedState
        lastEditingString = filterField.editingString
        guard encodedState != lastFieldEncodedState else { return }
        lastFieldEncodedState = encodedState
        lastStoreState = encodedState
        stateStore.setFilterFieldState(encodedState, forGroup: recentFiltersGroupIdentifier)
    }

    private func takeUpSavedState(_ savedState: Data?) {
        lastStoreState = savedState
        guard let savedState else {
            lastEditingString = filterField.editingString
            lastFieldEncodedState = filterField.encodedState
            return
        }
        isTakingUpSavedState = true
        defer {
            isTakingUpSavedState = false
            lastEditingString = filterField.editingString
            lastFieldEncodedState = filterField.encodedState
        }
        do {
            try filterField.restoreState(from: savedState)
        } catch {
            return
        }
        // Keep only the recent-filters history; never impose the previous page's active filter.
        filterField.filterTokens = []
    }

    private func takeUpStateSavedElsewhere() {
        let latestSavedState = stateStore.filterFieldState(forGroup: recentFiltersGroupIdentifier)
        guard latestSavedState != lastStoreState,
              filterField.filterTokens.isEmpty,
              filterField.editingString.isEmpty,
              filterField.currentEditor() == nil
        else { return }
        takeUpSavedState(latestSavedState)
    }
}
