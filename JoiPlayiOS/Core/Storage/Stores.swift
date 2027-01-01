import Foundation

private func jsonEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
}

/// Equivalente a `GameMap` / `GameMapKt`: `games.json` con la forma `{"map": {id: Game}}`.
enum GameMapStore {
    private struct GameMap: Codable {
        var map: [String: Game]
    }

    static var fileURL: URL { Paths.configuration.appendingPathComponent("games.json") }

    static func decode(_ data: Data) throws -> [Game] {
        let decoder = JSONDecoder()
        // La primera versión para iOS guardaba el mapa sin la clave "map".
        let map = try (try? decoder.decode(GameMap.self, from: data))?.map
            ?? decoder.decode([String: Game].self, from: data)
        return map.values
            .map { game in
                var game = game
                game.folder = Paths.relocated(game.folder)
                game.icon = game.icon.map { $0.hasPrefix("/") ? Paths.relocated($0) : $0 }
                return game
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    static func encode(_ games: [Game]) throws -> Data {
        try jsonEncoder().encode(GameMap(map: Dictionary(games.map { ($0.id, $0) }) { _, last in last }))
    }

    static func load() throws -> [Game] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        return try decode(Data(contentsOf: fileURL))
    }

    static func save(_ games: [Game]) throws {
        try encode(games).write(to: fileURL, options: .atomic)
    }
}

/// Ajustes globales y, por encima, los de cada juego en `<carpeta del juego>/settings.json`.
enum SettingsStore {
    static var fileURL: URL { Paths.configuration.appendingPathComponent("settings.json") }

    static func load() throws -> Settings {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return Settings.defaults() }
        let saved = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: fileURL))
        return Settings.defaults().overridden(by: saved)
    }

    static func save(_ settings: Settings) throws {
        try jsonEncoder().encode(settings).write(to: fileURL, options: .atomic)
    }

    static func gameFileURL(_ game: Game) -> URL {
        game.folderURL.appendingPathComponent("settings.json")
    }

    static func loadGame(_ game: Game) -> Settings? {
        if let data = try? Data(contentsOf: gameFileURL(game)),
           let settings = try? JSONDecoder().decode(Settings.self, from: data) {
            return settings
        }
        return game.isRenPy ? androidRenPyConfiguration(game) : nil
    }

    static func saveGame(_ settings: Settings?, for game: Game) throws {
        let url = gameFileURL(game)
        if let settings {
            try jsonEncoder().encode(settings).write(to: url, options: .atomic)
        } else if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    static func effective(for game: Game, global: Settings) -> Settings {
        loadGame(game).map(global.overridden(by:)) ?? global
    }

    /// El plugin de Ren'Py de Android guarda los ajustes del juego como booleanos sueltos en
    /// `configuration.json`: se respetan al traer una carpeta de juego desde Android.
    private static func androidRenPyConfiguration(_ game: Game) -> Settings? {
        let url = game.folderURL.appendingPathComponent("configuration.json")
        guard let data = try? Data(contentsOf: url),
              let values = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var settings = Settings()
        for (key, value) in values where key == "cheats" || key.hasPrefix("renpy_") {
            if let flag = value as? Bool { settings.renpy[key] = .bool(flag) }
        }
        return settings.renpy.isEmpty ? nil : settings
    }
}
