import Foundation

/// Sustituye a `RuntimeManager` (`utilities.r0`) + `PackageManager`: los runtimes van dentro de la app.
@MainActor
final class RuntimeManager {
    static let shared = RuntimeManager()
    private(set) var providers: [RuntimeProvider] = []

    private init() {}

    func register(_ provider: RuntimeProvider) {
        providers.append(provider)
    }

    func runtime(for type: String) -> RuntimeProvider? {
        providers.first { $0.canRun(type) }
    }

    func makeLaunchRequest(game: Game, settings: Settings, saveSlot: String? = nil) -> RuntimeLaunchRequest {
        let effective = SettingsStore.effective(for: game, global: settings)
        let post = ["pokefix", "inorifix", "pokeinput", "disableautotiles"]
            .filter { effective.essentials[$0]?.boolValue == true }
        return RuntimeLaunchRequest(game: game, settings: effective, saveSlot: saveSlot, postloadScripts: post)
    }
}
