// App entry point and main scene.

import SwiftUI

/// Hosts the single window scene and applies the app-wide accent color.
@main struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(AppTheme.accent)
        }
    }
}
