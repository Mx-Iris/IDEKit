/// The way an arrow key moves, shared by everything in IDEKit the arrow keys move through.
public enum MoveDirection: Hashable, Sendable, CaseIterable {
    case up
    case down
    case left
    case right
}
