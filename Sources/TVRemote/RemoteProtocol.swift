import Foundation
import Security

/// Wire protocol for the Samsung Tizen remote-control channel.
///
/// Verified against community research (zapper tv-remote-protocols.md,
/// samsung-tv-ws-api) — every message shape below is the documented one:
/// - keys:   {"method":"ms.remote.control","params":{"Cmd","DataOfCmd","TypeOfRemote"}}
/// - text:   TypeOfRemote "SendInputString" with base64 in DataOfCmd
/// - apps:   {"method":"ms.channel.emit","params":{"event":...,"to":"host","data":{...}}}
///
/// The TV never reports volume/source back, so callers must treat press as
/// fire-and-forget rather than reflecting state.
enum RemoteKey: String, CaseIterable, Hashable {
    case power = "KEY_POWER"
    case powerOff = "KEY_POWEROFF"
    case home = "KEY_HOME"
    case menu = "KEY_MENU"
    case source = "KEY_SOURCE"
    case hdmi = "KEY_HDMI"
    case up = "KEY_UP"
    case down = "KEY_DOWN"
    case left = "KEY_LEFT"
    case right = "KEY_RIGHT"
    case enter = "KEY_ENTER"
    case back = "KEY_RETURN"
    case exit = "KEY_EXIT"
    case volUp = "KEY_VOLUP"
    case volDown = "KEY_VOLDOWN"
    case mute = "KEY_MUTE"
    case chUp = "KEY_CHUP"
    case chDown = "KEY_CHDOWN"
    case play = "KEY_PLAY"
    case pause = "KEY_PAUSE"
    case stop = "KEY_STOP"
    case rewind = "KEY_REWIND"
    case forward = "KEY_FF"
    case info = "KEY_INFO"
    case guide = "KEY_GUIDE"
    case tools = "KEY_TOOLS"
    case caption = "KEY_CAPTION"
    case ambient = "KEY_AMBIENT"
    case sleep = "KEY_SLEEP"
    case red = "KEY_RED"
    case green = "KEY_GREEN"
    case yellow = "KEY_YELLOW"
    case blue = "KEY_BLUE"

    /// Digits are generated because there is no enum case per number.
    static func digit(_ n: Int) -> String { "KEY_\(n)" }
}

enum RemoteError: LocalizedError {
    case notConnected
    case rejected
    case timedOut
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "Not connected to the TV"
        case .rejected: return "TV rejected the key"
        case .timedOut: return "TV did not answer in time"
        case .transport(let m): return m
        }
    }
}

/// One message envelope. Kept separate from the client so the JSON shapes are
/// unit-testable without a socket.
enum RemoteMessage {

    static func key(_ key: String, press: Bool) -> Data {
        let dict: [String: Any] = [
            "method": "ms.remote.control",
            "params": [
                "Cmd": press ? "Click" : "Release",
                "DataOfCmd": key,
                "TypeOfRemote": "SendRemoteKey",
                "Option": "false",
            ] as [String: Any],
        ]
        return encode(dict)
    }

    /// Text goes base64-encoded inside DataOfCmd, closed by a separate
    /// SendInputEnd — not as one concatenated string.
    static func text(_ value: String) -> [Data] {
        let b64 = Data(value.utf8).base64EncodedString()
        let send: [String: Any] = [
            "method": "ms.remote.control",
            "params": [
                "Cmd": b64,
                "DataOfCmd": "base64",
                "TypeOfRemote": "SendInputString",
            ] as [String: Any],
        ]
        let end: [String: Any] = [
            "method": "ms.remote.control",
            "params": ["TypeOfRemote": "SendInputEnd"] as [String: Any],
        ]
        return [encode(send), encode(end)]
    }

    static func appList() -> Data {
        emit("ed.installedApp.get", data: nil)
    }

    /// action_type is NATIVE_LAUNCH for native apps, DEEP_LINK for web apps.
    /// Getting it wrong is why "app won't launch" happens, so the caller passes
    /// the app's own type through.
    static func launch(appId: String, native: Bool) -> Data {
        emit(
            "ed.apps.launch",
            data: [
                "appId": appId,
                "action_type": native ? "NATIVE_LAUNCH" : "DEEP_LINK",
                "metaTag": "",
            ]
        )
    }

    private static func emit(_ event: String, data: [String: Any]?) -> Data {
        var params: [String: Any] = ["event": event, "to": "host"]
        if let data { params["data"] = data }
        return encode(["method": "ms.channel.emit", "params": params])
    }

    private static func encode(_ dict: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: dict)) ?? Data()
    }
}

struct TVApp: Identifiable, Decodable, Hashable {
    let appId: String
    let name: String
    /// 2 = native, others are web/deep-link. Defaults when the field is absent.
    let appType: Int?

    var id: String { appId }
    var isNative: Bool { appType == 2 }

    enum CodingKeys: String, CodingKey {
        case appId, name
        case appType = "app_type"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Some firmware sends appId as a number.
        if let s = try? c.decode(String.self, forKey: .appId) {
            appId = s
        } else {
            appId = String(try c.decode(Int.self, forKey: .appId))
        }
        name = (try? c.decode(String.self, forKey: .name)) ?? "Unknown"
        appType = try? c.decode(Int.self, forKey: .appType)
    }
}

/// Identifies the app to the TV. The name is base64-encoded because the TV
/// parses it out of a query string; plain spaces/colons break the handshake.
enum RemoteIdentity {
    static let appName = "Hermes TV Remote"

    static var encoded: String {
        Data(appName.utf8).base64EncodedString()
    }
}
