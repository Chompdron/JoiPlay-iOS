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

    /// Partidas guardadas de Ren'Py, en la misma ruta que usa JoiPlay en Android.
    var savesURL: URL { folderURL.appendingPathComponent("saves", isDirectory: true) }

    var logsURL: URL { Paths.logs.appendingPathComponent(id, isDirectory: true) }

    /// `icon` puede ser una ruta absoluta (Android) o relativa a la carpeta del juego.
    var iconURL: URL? {
        guard let icon, !icon.isEmpty else { return nil }
        return icon.hasPrefix("/") ? URL(fileURLWithPath: icon) : folderURL.appendingPathComponent(icon)
    }

    var isRenPy: Bool { type.hasPrefix("renpy") }
}
