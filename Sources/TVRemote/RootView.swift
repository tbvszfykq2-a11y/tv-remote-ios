import SwiftUI

/// Small, local-only preferences. No account, no sync, no telemetry.
final class AppSettings: ObservableObject {
    @AppStorage("lastHost") var lastHost: String?
    @AppStorage("tvName") var tvName: String?
    @Published var muted = false
    @Published var holding: Set<RemoteKey> = []
}

struct RootView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Group {
            if client.state.isReady || isBusy {
                RemoteView()
            } else {
                ConnectView()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: client.state)
        .onAppear(perform: autoConnect)
    }

    /// A failed/connecting state on launch is still "mid-flight", so the user
    /// keeps the remote and its reconnect button rather than being bounced back
    /// to the form.
    private var isBusy: Bool {
        switch client.state {
        case .connecting, .awaitingApproval: return true
        case .failed: return settings.lastHost != nil
        default: return false
        }
    }

    private func autoConnect() {
        guard client.state == .idle, let host = settings.lastHost else { return }
        client.connect(to: host)
    }
}
