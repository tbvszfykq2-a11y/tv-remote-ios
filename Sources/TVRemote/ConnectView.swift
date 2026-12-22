import SwiftUI

/// Connection screen. Two ways in: scan the Wi-Fi, or type the address.
/// Pairing is a one-time TV-side approval; the token afterwards is silent.
struct ConnectView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var scanner = TVScanner()

    @State private var manualHost = ""
    @State private var localIP: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        localIP = scanner.detectLocalPrefix()
                        scanner.scan()
                    } label: {
                        Label(
                            scanner.state == .scanning ? "Scanning…" : "Scan Wi-Fi for my TV",
                            systemImage: "wifi"
                        )
                    }
                    .disabled(scanner.state == .scanning)

                    switch scanner.state {
                    case .done(let message) where !message.isEmpty:
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    default:
                        EmptyView()
                    }

                    if let ip = localIP {
                        Text("This phone is \(ip)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Discover")
                } footer: {
                    Text("The TV must be on the same Wi-Fi and powered on.")
                }

                if !scanner.found.isEmpty {
                    Section("Found") {
                        ForEach(scanner.found) { tv in
                            Button {
                                connect(tv.host)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tv.label).foregroundStyle(.primary)
                                    Text(tv.host).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section {
                    TextField("192.168.1.50", text: $manualHost)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Connect") { connect(manualHost) }
                        .disabled(!HostValidator.isValid(manualHost))
                } header: {
                    Text("Address")
                } footer: {
                    Text("TV: Settings › General › Network › Network Status › IP Settings.")
                }

                if case .connecting = client.state {
                    Section { HStack { ProgressView(); Text("Connecting…") } }
                }

                if case .failed(let message) = client.state {
                    Section("Problem") {
                        Text(message).font(.footnote)
                        Button("Try again") { connect(settings.lastHost ?? manualHost) }
                    }
                }

                Section("Pairing") {
                    Label(
                        "Accept the prompt on the TV once. The token is then stored in the Keychain.",
                        systemImage: "key.horizontal"
                    ).font(.footnote)
                    if let host = settings.lastHost, let pin = PinStore.display(host: host) {
                        HStack {
                            Text("Pinned").font(.footnote)
                            Spacer()
                            Text(pin).font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Button("Forget pairing to \(host)", role: .destructive) {
                            TokenStore.clear(for: host)
                            PinStore.reset(host: host)
                        }
                    }
                }
            }
            .navigationTitle("TV Remote")
            .onAppear { manualHost = settings.lastHost ?? "" }
        }
    }

    private func connect(_ host: String) {
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        guard HostValidator.isValid(trimmed) else { return }
        settings.lastHost = trimmed
        client.connect(to: trimmed)
    }
}
