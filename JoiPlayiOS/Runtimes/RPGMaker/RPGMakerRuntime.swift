import Foundation

enum RPGMakerError: LocalizedError {
    case notAGame(String)

    var errorDescription: String? {
        switch self {
        case .notAGame(let title):
            return "La carpeta de «\(title)» no existe o no tiene el archivo Game.ini ni mkxp.json de RPG Maker."
        }
    }
}

/// RPG Maker XP, VX y VX Ace, y los juegos adaptados a mkxp.
struct RPGMakerRuntime: RuntimeProvider {
    nonisolated static let types = ["rpgmxp", "rpgmvx", "rpgmvxace", "mkxp-z"]

    let info = RuntimeInfo(name: "RPG Maker", package: "cyou.joiplay.runtime.rpgmaker", types: RPGMakerRuntime.types, version: "mkxp-z")

    func canRun(_ type: String) -> Bool { info.types.contains(type) }

    func start(_ request: RuntimeLaunchRequest, status: @escaping (String) -> Void) async throws -> GameScreen {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: request.game.folder)) ?? []
        // Algunos juegos cambian el nombre del ejecutable y el de su .ini.
        guard names.contains(where: { $0.lowercased() == "mkxp.json" || $0.lowercased().hasSuffix(".ini") }) else {
            throw RPGMakerError.notAGame(request.game.title)
        }
        try await RGSSLauncher.launch(RGSSConfiguration(game: request.game, settings: request.settings))
    }
}
