import AppIntents
import Foundation

// Siri and the Shortcuts app. The actions run without opening Nexora.

/// One command from Siri or Shortcuts.
@MainActor
enum ControllerCall {
    /// A harmless read finds the way first (home, then EMQX). The command is then sent once, over that way,
    /// and never repeated, so nothing can run twice. At home that takes a POST, see LocalHTTP.send.
    static func run<Answer: Decodable>(_ answer: Answer.Type, _ command: (LightState) -> String) async throws -> Answer {
        let settings = SettingsStore().value
        let host = LocalHTTP.normalizeHost(settings.controllerHost)
        let local = LocalHTTP()
        if let reply = try? await local.send(host: host, method: "GET", path: "/api/state", form: nil, timeout: 2.5),
           reply.status == 200,
           let now = try? Station.decode(LightState.self, from: reply.body) {
            let path = command(now)
            return try decode(answer, from: await once {
                try await local.send(host: host, method: "POST", path: path, form: nil, timeout: 6)
            })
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
        return try decode(answer, from: await once {
            try await relay.request(method: "GET", path: path, form: nil)
        })
    }

    /// A command for the light itself.
    static func light(_ command: (LightState) -> String) async throws -> LightState {
        try await run(LightState.self, command)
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

// MARK: - Light

struct LightOnIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn the light on"
    static var description = IntentDescription("Turns the light on, at home or away.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try await ControllerCall.light { _ in "/api/state?on=1" }
        return .result(dialog: "The light is on.")
    }
}

struct LightOffIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn the light off"
    static var description = IntentDescription("Turns the light off, at home or away.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try await ControllerCall.light { _ in "/api/state?on=0" }
        return .result(dialog: "The light is off.")
    }
}

struct LightSwitchIntent: AppIntent {
    static var title: LocalizedStringResource = "Switch the light on or off"
    static var description = IntentDescription("Turns the light off if it's on, and on if it's off.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let light = try await ControllerCall.light { now in "/api/state?on=" + (now.on ? "0" : "1") }
        return .result(dialog: light.on ? "The light is on." : "The light is off.")
    }
}

struct LightBrightnessIntent: AppIntent {
    static var title: LocalizedStringResource = "Set the brightness"
    static var description = IntentDescription("Sets the light's brightness. If the light is off, it goes on.")
    static var parameterSummary: some ParameterSummary {
        Summary("Set the brightness to \(\.$percent) percent")
    }

    @Parameter(title: "Brightness", controlStyle: .slider, inclusiveRange: (1, 100),
               requestValueDialog: "How bright, from 1 to 100 percent?")
    var percent: Int

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let percent = self.percent
        let light = try await ControllerCall.light { _ in "/api/state?on=1&brightness=\(percent)" }
        return .result(dialog: "The light is at \(light.shownBrightness) percent.")
    }
}

// MARK: - Scenes

struct LightSceneEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Scene"
    static var defaultQuery = LightSceneQuery()

    /// The scene's name. Its number can change with a new sketch.
    var id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)", image: .init(systemName: SceneCatalog.icon(for: id)))
    }
}

struct LightSceneQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [LightSceneEntity] {
        SavedLists.scenes.filter { identifiers.contains($0) }.map { LightSceneEntity(id: $0) }
    }

    func entities(matching string: String) async throws -> [LightSceneEntity] {
        SavedLists.scenes.filter { $0.localizedCaseInsensitiveContains(string) }.map { LightSceneEntity(id: $0) }
    }

    func suggestedEntities() async throws -> [LightSceneEntity] {
        SavedLists.scenes.map { LightSceneEntity(id: $0) }
    }
}

struct LightSceneIntent: AppIntent {
    static var title: LocalizedStringResource = "Choose a scene"
    static var description = IntentDescription("Turns the light on with one of its scenes.")
    static var parameterSummary: some ParameterSummary {
        Summary("Choose the scene \(\.$scene)")
    }

    @Parameter(title: "Scene", requestValueDialog: "Which scene?")
    var scene: LightSceneEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let number = SavedLists.scenes.firstIndex(of: scene.id) else {
            throw StationError.message("Your light controller doesn't have this scene.")
        }
        let light = try await ControllerCall.light { _ in "/api/state?scene=\(number)" }
        return .result(dialog: "\(light.label) is on.")
    }
}

// MARK: - Remote keys

struct RemoteKeyEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Remote key"
    static var defaultQuery = RemoteKeyQuery()

    /// The infrared code, so a shortcut keeps sending the same after the key was renamed or moved.
    var id: String
    /// "Fan Power"
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: "av.remote"))
    }
}

struct RemoteKeyQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [RemoteKeyEntity] {
        SavedLists.keys.filter { identifiers.contains($0.code) }.map { RemoteKeyEntity(id: $0.code, name: $0.name) }
    }

    func entities(matching string: String) async throws -> [RemoteKeyEntity] {
        SavedLists.keys.filter { $0.name.localizedCaseInsensitiveContains(string) }.map { RemoteKeyEntity(id: $0.code, name: $0.name) }
    }

    func suggestedEntities() async throws -> [RemoteKeyEntity] {
        SavedLists.keys.map { RemoteKeyEntity(id: $0.code, name: $0.name) }
    }
}

struct RemoteKeyIntent: AppIntent {
    static var title: LocalizedStringResource = "Press a remote key"
    static var description = IntentDescription("Sends the original code of a key you saved in Nexora under Remotes, once.")
    static var parameterSummary: some ParameterSummary {
        Summary("Press \(\.$key)")
    }

    @Parameter(title: "Key", requestValueDialog: "Which key?")
    var key: RemoteKeyEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let code = FormEncoding.escape(key.id)
        _ = try await ControllerCall.run(IRState.self) { _ in "/api/ir/send?code=" + code }
        return .result(dialog: "\(key.name) was sent.")
    }
}

// MARK: - Sleep timer

struct SleepTimerIntent: AppIntent {
    static var title: LocalizedStringResource = "Set the sleep timer"
    static var description = IntentDescription("Turns the light off after a number of minutes, with the fade-out you last used in Nexora. 0 cancels the timer.")
    static var parameterSummary: some ParameterSummary {
        Summary("Turn the light off in \(\.$minutes) minutes")
    }

    @Parameter(title: "Minutes", inclusiveRange: (0, 720), requestValueDialog: "In how many minutes?")
    var minutes: Int

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let minutes = self.minutes
        // The same value as in TimerCard.
        let fade = min(UserDefaults.standard.object(forKey: "sleepFadeMinutes") as? Int ?? 5, minutes, 60)
        do {
            _ = try await ControllerCall.run(TimerState.self) { _ in
                minutes == 0 ? "/api/timer?sleep=0" : "/api/timer?sleep=\(minutes)&fade=\(fade)"
            }
        } catch StationError.http(404) {
            throw StationError.message("Your light controller needs the new sketch for this.")
        }
        return .result(dialog: minutes == 0 ? "The sleep timer is off." : "The light goes off in \(minutes) minutes.")
    }
}

// MARK: - What Siri and Shortcuts can offer

/// The scenes and remote keys the app saw last, so they are there without a connection too.
enum SavedLists {
    struct Key: Codable, Equatable {
        var code: String
        var name: String
    }

    static var scenes: [String] {
        UserDefaults.standard.stringArray(forKey: "siriScenes") ?? SceneCatalog.names
    }

    static var keys: [Key] {
        guard let data = UserDefaults.standard.data(forKey: "siriKeys") else { return [] }
        return (try? JSONDecoder().decode([Key].self, from: data)) ?? []
    }

    static func remember(scenes fresh: [String]) {
        guard !fresh.isEmpty, fresh != scenes else { return }
        UserDefaults.standard.set(fresh, forKey: "siriScenes")
        NexoraShortcuts.updateAppShortcutParameters()
    }

    static func remember(remotes: [RemoteProfile]) {
        var fresh: [Key] = []
        for (r, remote) in remotes.enumerated() {
            for (k, key) in remote.keys.enumerated() {
                let code = key.orig.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !code.isEmpty, !fresh.contains(where: { $0.code == code }) else { continue }
                let name = (remote.name.isEmpty ? "Remote \(r + 1)" : remote.name) + " " + (key.name.isEmpty ? "Key \(k + 1)" : key.name)
                fresh.append(Key(code: code, name: name))
            }
        }
        guard fresh != keys, let data = try? JSONEncoder().encode(fresh) else { return }
        UserDefaults.standard.set(data, forKey: "siriKeys")
        NexoraShortcuts.updateAppShortcutParameters()
    }
}

/// The phrases Siri knows without any setup. Each one has to contain the app's name.
struct NexoraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LightOnIntent(),
                    phrases: [
                        "Turn on the light with \(.applicationName)",
                        "\(.applicationName) light on"
                    ],
                    shortTitle: "Light on",
                    systemImageName: "lightbulb.fill")
        AppShortcut(intent: LightOffIntent(),
                    phrases: [
                        "Turn off the light with \(.applicationName)",
                        "\(.applicationName) light off"
                    ],
                    shortTitle: "Light off",
                    systemImageName: "lightbulb")
        AppShortcut(intent: LightSwitchIntent(),
                    phrases: [
                        "Switch the light with \(.applicationName)",
                        "Toggle the light with \(.applicationName)"
                    ],
                    shortTitle: "Light on or off",
                    systemImageName: "power")
        AppShortcut(intent: LightBrightnessIntent(),
                    phrases: [
                        "Set the brightness with \(.applicationName)",
                        "\(.applicationName) brightness"
                    ],
                    shortTitle: "Brightness",
                    systemImageName: "sun.max")
        AppShortcut(intent: LightSceneIntent(),
                    phrases: [
                        "Set \(\.$scene) with \(.applicationName)",
                        "\(.applicationName) scene \(\.$scene)",
                        "Choose a scene with \(.applicationName)"
                    ],
                    shortTitle: "Scene",
                    systemImageName: "sparkles")
        AppShortcut(intent: RemoteKeyIntent(),
                    phrases: [
                        "Press \(\.$key) with \(.applicationName)",
                        "Press a key with \(.applicationName)"
                    ],
                    shortTitle: "Remote key",
                    systemImageName: "av.remote")
        AppShortcut(intent: SleepTimerIntent(),
                    phrases: [
                        "Set the sleep timer with \(.applicationName)",
                        "\(.applicationName) sleep timer"
                    ],
                    shortTitle: "Sleep timer",
                    systemImageName: "moon.zzz")
    }
}
