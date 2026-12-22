import SwiftUI

@main
struct TVRemoteApp: App {
    @StateObject private var client = TVClient()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(client)
                .environmentObject(settings)
                .preferredColorScheme(.dark)
        }
    }
}
