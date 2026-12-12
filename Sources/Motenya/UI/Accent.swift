#if canImport(UIKit)
import SwiftUI

public extension Motenya {
    /// The accent in both modes, unless `appearance` sets one.
    @available(*, deprecated, message: "Use appearance, which also sets the other colours, light/dark mode, radius, font and logo.")
    static var accentColor: Color? {
        get { legacyAccentColor }
        set { legacyAccentColor = newValue }
    }

    internal static var legacyAccentColor: Color?
}
#endif
