import Domain
import SwiftUI

public extension Appearance {
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}

public extension SettingsModel {
    var colorScheme: ColorScheme { settings.appearance.colorScheme }
    var isDark: Bool { settings.appearance == .dark }
}
