import AppIntents
import Foundation

// Siri and the Shortcuts app. The actions run without opening Nexora.

/// One command from Siri or Shortcuts.
@MainActor
enum ControllerCall {
    /// A harmless read finds the way first (home, then EMQX). The command is then sent once, over that way,
    /// and never repeated, so nothing can run twice. At home that takes a POST, see LocalHTTP.send.
    static func run(_ command: (LightState) -> String) async throws -> LightState {
        let settings = SettingsStore().value
        let host = LocalHTTP.normalizeHost(settings.controllerHost)
        let local = LocalHTTP()
        if let reply = try? await local.send(host: host, method: "GET", path: "/api/state", form: nil, timeout: 2.5),
           reply.status == 200,
           let now = try? Station.decode(LightState.self, from: reply.body) {
            let path = command(now)
            let answer = try await once {
                try await local.send(host: host, method: "POST", path: path, form: nil, timeout: 6)
            }
            return try decode(LightState.self, from: answer)
        }

        guard settings.relayConfigured else { throw StationError.offline }
        let relay = RelayClient()
        var online: Bool?
        relay.onHubStatus = { online = $0 }
        do {
            try await relay.connect(settings)
        } catch {
            throw StationError.message(Station.message(for: error))
        }
        defer { relay.disconnect() }
        // EMQX sends the light controller's retained status right after subscribing.
        for _ in 0..<30 where online == nil {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard online == true else { throw StationError.offline }
        let reply = try await relay.request(method: "GET", path: "/api/state", form: nil)
        let path = command(try decode(LightState.self, from: reply))
        let answer = try await once {
            try await relay.request(method: "GET", path: path, form: nil)
        }
        return try decode(LightState.self, from: answer)
    }

    /// The same checks as Station.fetch: any status except 2xx becomes a readable message.
    private static func decode<T: Decodable>(_ type: T.Type, from reply: HTTPReply) throws -> T {
        guard (200..<300).contains(reply.status) else {
            if let apiError = try? Station.decode(APIErrorBody.self, from: reply.body) {
                throw StationError.message(apiError.error)
            }
            throw StationError.http(reply.status)
        }
        guard let value = try? Station.decode(T.self, from: reply.body) else { throw StationError.badData }
        return value
    }

    /// Sends the command. If no answer comes back, it may have arrived all the same, so Siri says exactly that.
    private static func once(_ send: () async throws -> HTTPReply) async throws -> HTTPReply {
        do {
            return try await send()
        } catch {
            throw StationError.message("No answer from the light controller. It may have worked anyway, "
                                       + "so check before you try again.")
        }
    }
}

/// Without this, Siri and Shortcuts only say that something went wrong.
extension StationError: CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource {
        "\(errorDescription ?? "Something went wrong.")"
    }
}

struct LightOffIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn the light off"
    static var description = IntentDescription("Turns the light off, at home or away.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try await ControllerCall.run { _ in "/api/state?on=0" }
        return .result(dialog: "The light is off.")
    }
}

/// The phrases Siri knows without any setup. Each one has to contain the app's name.
struct NexoraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LightOffIntent(),
                    phrases: [
                        "Turn off the light with \(.applicationName)",
                        "\(.applicationName) light off"
                    ],
                    shortTitle: "Light off",
                    systemImageName: "lightbulb")
    }
}
