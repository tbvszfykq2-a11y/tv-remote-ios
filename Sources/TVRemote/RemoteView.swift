import SwiftUI

/// The remote. Sized for one thumb: big targets, D-pad dead centre, destructive
/// and rare actions pushed to the edges so they are not hit by accident.
struct RemoteView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var settings: AppSettings

    @State private var showingApps = false
    @State private var showingKeyboard = false
    @State private var text = ""

    var body: some View {
        VStack(spacing: 14) {
            header

            HStack(spacing: 10) {
                pill(systemImage: "power", label: "Power") { client.press(.power) }
                pill(systemImage: "house", label: "Home") { client.press(.home) }
                pill(systemImage: "rectangle.on.rectangle", label: "Source") { client.press(.source) }
            }

            directionPad

            HStack(spacing: 10) {
                pill(systemImage: "return", label: "Back") { client.press(.back) }
                pill(systemImage: "list.bullet", label: "Menu") { client.press(.menu) }
                pill(systemImage: "info.circle", label: "Info") { client.press(.info) }
            }

            HStack(spacing: 12) {
                holdButton(systemImage: "speaker.minus.fill", label: "Vol −", key: .volDown)
                Button {
                    client.press(.mute)
                    settings.muted.toggle()
                } label: {
                    Image(systemName: settings.muted ? "speaker.slash.fill" : "speaker.slash")
                        .font(.title3).frame(width: 52, height: 52)
                }
                .buttonStyle(SquircleStyle())
                holdButton(systemImage: "speaker.plus.fill", label: "Vol +", key: .volUp)

                Button { showingApps = true } label: {
                    Image(systemName: "square.grid.2x2").font(.title3)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(SquircleStyle())
            }

            HStack(spacing: 10) {
                pill(systemImage: "chevron.up", label: "CH +") { client.press(.chUp) }
                pill(systemImage: "chevron.down", label: "CH −") { client.press(.chDown) }
                pill(systemImage: "keyboard", label: "Type") { showingKeyboard = true }
                pill(systemImage: "sleep", label: "Sleep") { client.press(.sleep) }
            }

            Spacer(minLength: 0)

            if case .failed(let message) = client.state {
                Text(message).font(.caption).foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .sheet(isPresented: $showingApps) { AppsView() }
        .sheet(isPresented: $showingKeyboard) { keyboardSheet }
    }

    private var header: some View {
        HStack {
            Circle()
                .fill(stateColor)
                .frame(width: 8, height: 8)
            Text(settings.tvName ?? settings.lastHost ?? "TV")
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            Spacer()
            Text(stateLabel).font(.caption).foregroundStyle(.secondary)
            if !client.state.isReady {
                Button("Reconnect") {
                    if let host = settings.lastHost { client.connect(to: host) }
                }
                .font(.caption)
            }
        }
    }

    private var stateColor: Color {
        switch client.state {
        case .ready: return .green
        case .connecting, .awaitingApproval: return .yellow
        case .failed: return .red
        case .idle: return .gray
        }
    }

    private var stateLabel: String {
        switch client.state {
        case .ready: return "connected"
        case .connecting: return "connecting"
        case .awaitingApproval: return "accept on TV"
        case .failed: return "offline"
        case .idle: return "idle"
        }
    }

    /// Cross-shaped pad with a centre select. Repeated taps are the main
    /// interaction, so the hit area is the full quadrant, not just the glyph.
    private var directionPad: some View {
        VStack(spacing: 6) {
            padButton(systemImage: "chevron.up", key: .up)
            HStack(spacing: 6) {
                padButton(systemImage: "chevron.left", key: .left)
                Button { client.press(.enter) } label: {
                    Text("OK").font(.headline)
                        .frame(maxWidth: .infinity).frame(height: 62)
                }
                .buttonStyle(SquircleStyle())
                .tint(.blue)
                .frame(width: 108)
                padButton(systemImage: "chevron.right", key: .right)
            }
            padButton(systemImage: "chevron.down", key: .down)
        }
    }

    private func padButton(systemImage: String, key: RemoteKey) -> some View {
        Button { client.press(key) } label: {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity).frame(height: 52)
        }
        .buttonStyle(SquircleStyle())
    }

    private func pill(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage).font(.callout)
                Text(label).font(.caption2)
            }
            .frame(maxWidth: .infinity).frame(height: 48)
        }
        .buttonStyle(SquircleStyle())
    }

    /// Volume/channel need hold-to-repeat. DragGesture on the button distinguishes
    /// a tap from a hold, so a quick tap still sends exactly one step.
    private func holdButton(systemImage: String, label: String, key: RemoteKey) -> some View {
        Button { } label: {
            Image(systemName: systemImage).font(.title3)
                .frame(width: 52, height: 52)
        }
        .buttonStyle(SquircleStyle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !settings.holding.contains(key) {
                        settings.holding.insert(key)
                        client.holdStart(key)
                    }
                }
                .onEnded { _ in
                    settings.holding.remove(key)
                    client.holdEnd(key)
                }
        )
        .accessibilityLabel(label)
    }

    private var keyboardSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Text to send", text: $text, axis: .vertical)
                        .lineLimit(3...6)
                } footer: {
                    Text("Works where the TV shows a text cursor. Tapping outside a field first can be required.")
                }
                Section {
                    Button("Send") {
                        client.sendText(text)
                        text = ""
                        showingKeyboard = false
                    }
                    .disabled(text.isEmpty)
                    ForEach(["Backspace", "Enter"], id: \.self) { special in
                        Button(special) {
                            client.press(special == "Enter" ? .enter : .back)
                        }
                    }
                }
            }
            .navigationTitle("Type")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { showingKeyboard = false }
                }
            }
        }
    }
}

/// Chunky rounded control shared by every button so the layout stays calm.
struct SquircleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.secondary.opacity(0.35) : Color.secondary.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
