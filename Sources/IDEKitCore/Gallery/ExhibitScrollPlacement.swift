/// Where an exhibit gallery puts what it scrolls to.
///
/// Something higher than the viewport cannot be centered; its top goes to the viewport's top instead.
public enum ExhibitScrollPlacement: Hashable, Sendable {
    /// The shortest way that shows it; nothing when it is already on screen or fills the viewport.
    case minimal
    /// To the middle of the page, unless it is already on screen or fills the viewport.
    case centeredIfNeeded
    /// To the middle of the page.
    case centered
}
