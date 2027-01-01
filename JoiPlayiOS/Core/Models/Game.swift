import Foundation

/// Equivalente a `cyou.joiplay.commons.models.Game` (kotlinx.serialization).
/// Mismas claves JSON que Android para interoperar con backups.
struct Game: Codable, Identifiable, Hashable {
    var title: String
    var id: String
    var folder: String
    var execFile: String?
    var icon: String?
    var version: String?
    var type: String
    var scoped: Bool?
    var date: Int64?
    var playCount: Int?
    var isFolder: Bool?
    var parentGame: String?

    var folderURL: URL { URL(fileURLWithPath: folder, isDirectory: true) }

    /// Partidas guardadas de Ren'Py, en la misma ruta que usa JoiPlay en Android, y carpeta de datos de
    /// los juegos de Godot y RPG Maker.
    var savesURL: URL { folderURL.appendingPathComponent("saves", isDirectory: true) }

    var logsURL: URL { Paths.logs.appendingPathComponent(id, isDirectory: true) }
    /// Archivos que prepara un motor nativo para abrir el juego.
    var runtimeURL: URL { Paths.runtimes.appendingPathComponent(id, isDirectory: true) }

    /// `icon` puede ser una ruta absoluta (Android) o relativa a la carpeta del juego.
    var iconURL: URL? {
        guard let icon, !icon.isEmpty else { return nil }
        return icon.hasPrefix("/") ? URL(fileURLWithPath: icon) : folderURL.appendingPathComponent(icon)
    }

    var isRenPy: Bool { type.hasPrefix("renpy") }
    var isRPGMaker: Bool { RPGMakerRuntime.types.contains(type) }
    var isGodot: Bool { GodotRuntime.types.contains(type) }
    var isFlash: Bool { RuffleRuntime.types.contains(type) }
    /// Los motores nativos apuntan lo que pasa en cada partida.
    var hasLogs: Bool { isRenPy || isRPGMaker || isGodot }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case title, newest, mostPlayed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .title: return "Título"
        case .newest: return "Añadidos hace poco"
        case .mostPlayed: return "Más jugados"
        }
    }

    /// Con la misma fecha o las mismas veces, por título.
    func sort(_ games: [Game]) -> [Game] {
        func rank(_ game: Game) -> Int64 {
            switch self {
            case .title: return 0
            case .newest: return game.date ?? 0
            case .mostPlayed: return Int64(game.playCount ?? 0)
            }
        }
        return games.sorted {
            rank($0) == rank($1) ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : rank($0) > rank($1)
        }
    }
}
