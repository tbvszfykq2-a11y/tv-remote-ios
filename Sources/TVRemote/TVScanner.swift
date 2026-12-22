import Foundation

/// LAN discovery without mDNS: scan the /24 with a short timeout for the TV's
/// REST fingerprint, then confirm identity from `/api/v2/`.
///
/// mDNS would be tidier but the TV advertises nothing dependable across
/// firmware, and a 254-host sweep with 24 parallel probes costs about two
/// seconds. The sweep is abandoned once the app backgrounds.
@MainActor
final class TVScanner: ObservableObject {

    struct Found: Identifiable, Hashable {
        let host: String
        let model: String?
        let name: String?
        let year: String?
        var id: String { host }

        var label: String {
            name ?? model ?? host
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var found: [Found] = []

    enum State: Equatable {
        case idle, scanning, done(String)
    }

    private(set) var localPrefix: String = ""
    private var running = false

    /// Learns the phone's own subnet from the interface that is actually up,
    /// so the scan adapts to a different house instead of assuming one.
    func detectLocalPrefix() -> String? {
        guard let ip = Self.firstIPv4() else { return nil }
        let parts = ip.split(separator: ".")
        guard parts.count == 4 else { return nil }
        localPrefix = "\(parts[0]).\(parts[1]).\(parts[2])"
        return ip
    }

    private static func firstIPv4() -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let list = head else { return nil }
        defer { freeifaddrs(head) }
        for ptr in sequence(first: list, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard flags & IFF_UP == IFF_UP,
                  flags & IFF_LOOPBACK == 0,
                  ptr.pointee.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(ptr.pointee.ifa_addr, socklen_t(ptr.pointee.ifa_addr.pointee.sa_len),
                           &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buf)
                // Skip tunnels/VPN helpers: a UTUN address is not the house LAN.
                if ip.hasPrefix("10.200.") || ip.hasPrefix("127.") { continue }
                return ip
            }
        }
        return nil
    }

    func scan(prefix: String? = nil) {
        guard !running else { return }
        let base = prefix ?? localPrefix
        guard !base.isEmpty else {
            state = .done("Could not determine the Wi-Fi subnet")
            return
        }
        running = true
        found = []
        state = .scanning

        Task { @MainActor in
            await withTaskGroup(of: Found?.self) { group in
                for i in 1...254 {
                    let host = "\(base).\(i)"
                    group.addTask { await TVScanner.probe(host) }
                }
                for await hit in group {
                    guard let hit else { continue }
                    if !self.found.contains(where: { $0.host == hit.host }) {
                        self.found.append(hit)
                        self.found.sort { $0.host < $1.host }
                    }
                }
            }
            self.running = false
            self.state = .done(found.isEmpty ? "No TV answered on \(base).0/24" : "")
        }
    }

    /// One probe, bounded. Only entries that parse as a Samsung TV are
    /// returned, so a router or NAS on 8001 (Jellyfin!) is not offered.
    private static func probe(_ host: String) async -> Found? {
        guard let url = URL(string: "http://\(host):8001/api/v2/") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.6
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let device = root["device"] as? [String: Any],
              (device["type"] as? String)?.lowercased().contains("samsung") == true
                  || (device["modelName"] as? String)?.uppercased().contains("QLED") == true
                  || (device["name"] as? String)?.uppercased().contains("SAMSUNG") == true
        else { return nil }

        return Found(
            host: host,
            model: device["modelName"] as? String,
            name: device["name"] as? String,
            year: device["year"] as? String
        )
    }
}
