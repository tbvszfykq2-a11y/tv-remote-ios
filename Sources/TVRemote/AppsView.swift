import SwiftUI

/// Installed apps, read from the TV itself. Firmware that refuses
/// `ed.installedApp.get` gets a curated fallback, flagged as such — never a
/// silent empty list.
struct AppsView: View {
    @EnvironmentObject private var client: TVClient
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""

    /// Region/year-variable IDs, used only when the TV reports nothing.
    private let fallback: [TVApp] = [
        TVApp(rawId: "3201907018807", name: "Netflix", appType: 2),
        TVApp(rawId: "111299001912", name: "YouTube", appType: 2),
        TVApp(rawId: "3201910019365", name: "Prime Video", appType: 2),
        TVApp(rawId: "3201901017640", name: "Disney+", appType: 2),
        TVApp(rawId: "3201606009684", name: "Spotify", appType: 2),
        TVApp(rawId: "3201807016597", name: "Apple TV", appType: 2),
    ]

    private var usingFallback: Bool { client.apps.isEmpty }

    private var source: [TVApp] {
        usingFallback ? fallback : client.apps
    }

    private var filtered: [TVApp] {
        guard !query.isEmpty else { return source }
        return source.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if usingFallback {
                    Section {
                        Text("This firmware did not report its app list, so these are known IDs. One may open the wrong app for your region.")
                            .font(.footnote)
                        Button("Ask TV again") { client.loadApps() }
                    }
                }
                Section(usingFallback ? "Known shortcuts" : "Installed") {
                    ForEach(filtered) { app in
                        Button {
                            client.launch(app)
                            dismiss()
                        } label: {
                            HStack {
                                Text(app.name).foregroundStyle(.primary)
                                Spacer()
                                if app.isNative {
                                    Text("native").font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Filter apps")
            .navigationTitle("Apps")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                if client.apps.isEmpty { client.loadApps() }
            }
        }
    }
}
