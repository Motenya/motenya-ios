import Foundation

/// `#rrggbb` as components in 0…1; nil for anything else.
struct RGBColor: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init?(hex: String?) {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }
}

#if canImport(UIKit)
import SwiftUI

extension SupportContext {
    /// The widget's accent, else the app's tint.
    var accent: Color {
        guard let rgb = RGBColor(hex: config.look.accent) else { return .accentColor }
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}
#endif
