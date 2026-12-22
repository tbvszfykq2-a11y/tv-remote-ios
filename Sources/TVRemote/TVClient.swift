import Foundation

/// The pairing/control channel to one TV.
///
/// Connection sequence, in order, because the TV is strict about it:
/// 1. `wss://host:8002/api/v2/channels/samsung.remote.control?name=<b64>[&token=…]`
/// 2. TV answers `ms.channel.connect`; an existing token arrives as
///    `data.token`, a first-time pairing arrives as `data.clients[].token`.
/// 3. Only then may anything be sent.
///
/// Reconnects use backoff with jitter because TVs are slow to wake and drop the
/// socket on a source change. Key presses are not retried — a duplicate would
/// double-fire — only the connection is.
@MainActor
final class TVClient: NSObject, ObservableObject {

    enum State: Equatable {
        case idle
        case connecting
        case awaitingApproval
        case ready
        case failed(String)

        var isReady: Bool { self == .ready }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var apps: [TVApp] = []
    @Published var lastError: String?

    private var task: URLSessionWebSocketTask?
    private var session: URLSession!
    private var host: String = ""
    private var retryAttempt = 0
    private var retryWork: DispatchWorkItem?
    private var wantsConnection = false
    private var awaitingAppList = false

    override init() {
        super.init()
        // `waitsForConnectivity` is a config flag and does apply to WebSocket
        // tasks; the constructor cannot take a URLRequest, so it stays here.
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.waitsForConnectivity = true
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }

    // MARK: - Lifecycle

    func connect(to host: String) {
        guard HostValidator.isValid(host) else {
            state = .failed("Not a valid address")
            return
        }
        self.host = host.trimmingCharacters(in: .whitespaces)
        wantsConnection = true
        retryAttempt = 0
        open()
    }

    func disconnect() {
        wantsConnection = false
        retryWork?.cancel()
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        state = .idle
    }

    private func open() {
        task?.cancel(with: .goingAway, reason: nil)
        retryWork?.cancel()
        state = .connecting

        var comps = URLComponents()
        comps.scheme = "wss"
        comps.host = host
        comps.port = 8002
        comps.path = "/api/v2/channels/samsung.remote.control"
        var items = [URLQueryItem(name: "name", value: RemoteIdentity.encoded)]
        if let token = TokenStore.token(for: host) {
            items.append(URLQueryItem(name: "token", value: token))
        }
        comps.queryItems = items

        guard let url = comps.url else {
            state = .failed("Could not build the TV address")
            return
        }

        let t = session.webSocketTask(with: url)
        t.maximumMessageSize = 512 * 1024
        t.resume()
        task = t
        receiveLoop()
        scheduleWatchdog()
    }

    /// The TV can accept the socket and then never speak. Without this the UI
    /// sits on "connecting" forever.
    private func scheduleWatchdog() {
        retryWork?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, !self.state.isReady else { return }
                self.fail("TV did not answer — is it awake and on the same network?")
            }
        }
        retryWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 18, execute: item)
    }

    private func fail(_ message: String) {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        state = .failed(message)
        lastError = message
        scheduleReconnect()
    }

    /// Exponential backoff with jitter, capped. A TV waking from standby can
    /// take ~20 s to listen again, so early retries must be quick.
    private func scheduleReconnect() {
        guard wantsConnection, retryAttempt < 6 else { return }
        retryAttempt += 1
        let base = min(pow(2.0, Double(retryAttempt)), 20)
        let delay = base + Double.random(in: 0...0.9)
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.wantsConnection else { return }
                self.open()
            }
        }
        retryWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func receiveLoop() {
        task?.receive { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .failure(let err):
                    guard self.wantsConnection, self.task != nil else { return }
                    self.fail("Connection lost: \(err.localizedDescription)")
                case .success(let message):
                    self.handle(message)
                    self.receiveLoop()
                }
            }
        }
    }

    // MARK: - Inbound

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        let data: Data
        switch message {
        case .data(let d): data = d
        case .string(let s): data = Data(s.utf8)
        @unknown default: return
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = root["event"] as? String else { return }

        let payload = root["data"] as? [String: Any]

        switch event {
        case "ms.channel.connect":
            tokenFromConnect(payload)
            retryAttempt = 0
            lastError = nil
            // The TV sends connect before it has registered us; a key fired
            // immediately is dropped. Hold the ready gate briefly.
            state = .awaitingApproval
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                if self.state == .awaitingApproval { self.state = .ready }
            }

        case "ms.channel.unauthorized":
            fail("Not authorised — accept the prompt on the TV, then retry")

        case "ms.error":
            lastError = (payload?["message"] as? String) ?? "TV reported an error"

        case "ed.installedApp.get":
            if let nested = payload?["data"] as? [String: Any],
               let list = nested["data"] as? [[String: Any]] {
                decodeApps(list)
            }
            awaitingAppList = false

        default:
            break
        }
    }

    private func tokenFromConnect(_ payload: [String: Any]?) {
        if let token = payload?["token"] as? String, !token.isEmpty {
            TokenStore.set(token, for: host)
            return
        }
        // First pairing: the TV lists the client it just authorised.
        if let clients = payload?["clients"] as? [[String: Any]],
           let token = clients.first?["token"] as? String, !token.isEmpty {
            TokenStore.set(token, for: host)
        }
    }

    private func decodeApps(_ list: [[String: Any]]) {
        let parsed: [TVApp] = list.compactMap { raw in
            guard let id = raw["appId"].map({ "\($0)" }), let name = raw["name"] as? String else {
                return nil
            }
            return TVApp(rawId: id, name: name, appType: raw["app_type"] as? Int)
        }
        apps = parsed
            .filter { !$0.appId.isEmpty && !$0.name.isEmpty }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Outbound

    func send(_ payload: Data) {
        guard state.isReady, let task else { return }
        task.send(.data(payload)) { [weak self] err in
            guard let err else { return }
            Task { @MainActor in
                self?.lastError = "Send failed: \(err.localizedDescription)"
            }
        }
    }

    func press(_ key: RemoteKey) { press(key.rawValue) }

    /// Press/release pair. `hold` skips the release so the TV repeats.
    func press(_ key: String, hold: Bool = false) {
        send(RemoteMessage.key(key, press: true))
        guard !hold else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            self.send(RemoteMessage.key(key, press: false))
        }
    }

    /// Holds a key down for the length of a drag, so volume ramps instead of
    /// stepping once per tap.
    func holdStart(_ key: RemoteKey) { send(RemoteMessage.key(key.rawValue, press: true)) }
    func holdEnd(_ key: RemoteKey) { send(RemoteMessage.key(key.rawValue, press: false)) }

    func sendText(_ text: String) {
        for frame in RemoteMessage.text(text) { send(frame) }
    }

    func loadApps() {
        guard !awaitingAppList else { return }
        awaitingAppList = true
        send(RemoteMessage.appList())
        // Some 2022+ firmware returns nothing at all; stop waiting quietly.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            self.awaitingAppList = false
        }
    }

    func launch(_ app: TVApp) {
        send(RemoteMessage.launch(appId: app.appId, native: app.isNative))
    }
}

extension TVApp {
    init(rawId: String, name: String, appType: Int?) {
        self.appId = rawId
        self.name = name
        self.appType = appType
    }
}

// MARK: - TLS

extension TVClient: URLSessionWebSocketDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // Scoped to `Foundation.URLSession` because `TVRemote` now also has a
        // domain type called URLSession-free `URLSessionWebSocketDelegate`; the
        // challenge's namespace still resolves to the SDK type here.
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let host = challenge.protectionSpace.host
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        if PinStore.isPinned(host: host) {
            // Cert changed: a re-flashed TV, or something impersonating it.
            completionHandler(
                PinStore.matches(host: host, cert: leaf) ? .useCredential : .cancelAuthenticationChallenge,
                URLCredential(trust: trust)
            )
            return
        }
        PinStore.pin(host: host, cert: leaf)
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    nonisolated func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        Task { @MainActor in
            guard self.wantsConnection else { return }
            self.fail("TV closed the connection")
        }
    }
}

enum HostValidator {
    /// IPv4 literals and plain hostnames only — a query string smuggled into the
    /// host field would break the URL that carries the pairing token.
    static func isValid(_ raw: String) -> Bool {
        let host = raw.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, host.count <= 253,
              host.rangeOfCharacter(from: CharacterSet(charactersIn: "/?&=# ")) == nil else {
            return false
        }
        let parts = host.split(separator: ".")
        if parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) { return true }
        return host.rangeOfCharacter(
            from: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.")
        ) != nil
    }
}
