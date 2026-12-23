import SwiftUI

@main
struct FervApp: App {
    var body: some Scene {
        WindowGroup("Ferv") {
            Color.clear
                .frame(minWidth: 1100, minHeight: 680)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
