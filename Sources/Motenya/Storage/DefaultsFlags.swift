import Foundation

/// Boolean flags in UserDefaults (no personal data), shareable across concurrency domains.
// UserDefaults is documented as thread-safe but not annotated `Sendable`; this wrapper only reads
// and writes booleans through it.
struct DefaultsFlags: @unchecked Sendable {
    let defaults: UserDefaults

    func isSet(_ key: String) -> Bool { defaults.bool(forKey: key) }
    func set(_ key: String) { defaults.set(true, forKey: key) }
}
