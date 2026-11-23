import Foundation

/// A Motenya push, as found under `"motenya"` in an APNs payload:
/// `{ "widgetId", "ticketNumber", "event": "reply" | "status" }`.
struct MotenyaNotification: Sendable, Equatable {
    enum Event: String, Sendable {
        case reply, status
    }

    let widgetId: String
    let ticketNumber: Int
    let event: Event

    /// The payload's Motenya part, or nil when it is not one of ours.
    static func parse(_ userInfo: [AnyHashable: Any]) -> MotenyaNotification? {
        guard
            let motenya = userInfo["motenya"] as? [AnyHashable: Any],
            let widgetId = motenya["widgetId"] as? String, !widgetId.isEmpty,
            let ticketNumber = number(motenya["ticketNumber"]), ticketNumber > 0,
            let event = (motenya["event"] as? String).flatMap(Event.init(rawValue:))
        else { return nil }
        return MotenyaNotification(widgetId: widgetId, ticketNumber: ticketNumber, event: event)
    }

    /// JSON numbers arrive as `NSNumber`; a string of digits is taken too.
    private static func number(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let text = value as? String { return Int(text) }
        return nil
    }
}

/// How a Motenya push is shown while the app is in the foreground.
enum PushPresentation: Equatable {
    case notOurs
    /// Support is already showing that ticket.
    case suppress
    case show(badge: Bool)

    static func decide(_ notification: MotenyaNotification?, configuredWidgetId: String?, visibleTickets: Set<Int>, badgeEnabled: Bool) -> PushPresentation {
        guard let notification, notification.widgetId == configuredWidgetId else { return .notOurs }
        return visibleTickets.contains(notification.ticketNumber) ? .suppress : .show(badge: badgeEnabled)
    }
}

/// The tickets support shows right now (a thread, or the open chat).
@MainActor
enum VisibleTickets {
    private static var counts: [Int: Int] = [:]

    static var current: Set<Int> { Set(counts.keys) }

    static func appeared(_ number: Int) {
        counts[number, default: 0] += 1
    }

    static func disappeared(_ number: Int) {
        guard let count = counts[number] else { return }
        counts[number] = count > 1 ? count - 1 : nil
    }
}
