import Foundation

/// When the composer tells the team "typing": `true` on input but at most once per
/// `minimumInterval`, and `false` after `idleTimeout` without input or when the message goes.
/// Pure; the caller schedules the idle timer.
struct TypingThrottle: Sendable {
    static let minimumInterval: TimeInterval = 2
    static let idleTimeout: Duration = .seconds(3)

    /// When `true` was last sent; nil while not typing.
    private var lastTrueAt: TimeInterval?

    /// A keystroke at `now` (seconds, monotonic): whether to send `true`.
    mutating func keystroke(at now: TimeInterval) -> Bool {
        if let last = lastTrueAt, now - last < Self.minimumInterval { return false }
        lastTrueAt = now
        return true
    }

    /// The idle timer fired or the message went: whether to send `false`.
    mutating func stop() -> Bool {
        guard lastTrueAt != nil else { return false }
        lastTrueAt = nil
        return true
    }
}
