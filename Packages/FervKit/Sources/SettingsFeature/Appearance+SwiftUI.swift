import Domain
import SwiftUI

public extension Appearance {
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}
