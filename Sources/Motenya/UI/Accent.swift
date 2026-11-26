#if canImport(UIKit)
import SwiftUI

public extension Motenya {
    /// The support UI's accent colour, set in your app's code; nil (the default) uses your app's
    /// accent colour. Set it before showing support.
    ///
    /// ```swift
    /// Motenya.accentColor = Color("BrandBlue")
    /// ```
    static var accentColor: Color?
}

extension SupportContext {
    /// The app's accent for support, else its accent colour.
    @MainActor var accent: Color { Motenya.accentColor ?? .accentColor }
}
#endif
