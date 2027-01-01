import Foundation

/// Rutas iOS equivalentes a las de Android:
///   filesDir/configuration  -> Application Support/configuration
///   /sdcard/JoiPlay/games   -> Documents/JoiPlay/games (visible en la app Archivos)
enum Paths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    static var configuration: URL {
        applicationSupport.appendingPathComponent("configuration", isDirectory: true)
    }

    static var joiplay: URL { documents.appendingPathComponent("JoiPlay", isDirectory: true) }
    static var gamesRoot: URL { joiplay.appendingPathComponent("games", isDirectory: true) }
    static var screenshots: URL { joiplay.appendingPathComponent("screenshots", isDirectory: true) }
    static var userPatches: URL { joiplay.appendingPathComponent("patches.json") }
    /// Recursos comunes de RPG Maker, que pone el usuario.
    static var rtp: URL { joiplay.appendingPathComponent("RTP", isDirectory: true) }

    static var engines: URL { applicationSupport.appendingPathComponent("engines", isDirectory: true) }
    static var logs: URL { applicationSupport.appendingPathComponent("logs", isDirectory: true) }
    /// Lo que los motores nativos generan para cada juego. Se puede borrar.
    static var runtimes: URL { applicationSupport.appendingPathComponent("runtimes", isDirectory: true) }
    static var backups: URL { applicationSupport.appendingPathComponent("backups", isDirectory: true) }
    static var multipersistent: URL {
        applicationSupport.appendingPathComponent("multipersistent", isDirectory: true)
    }

    static func gameFolder(_ id: String) -> URL {
        gamesRoot.appendingPathComponent(id, isDirectory: true)
    }

    /// iOS cambia la ruta del contenedor al actualizar o reinstalar la app: las rutas absolutas
    /// guardadas en games.json se pasan al contenedor actual.
    static func relocated(_ path: String) -> String {
        guard !FileManager.default.fileExists(atPath: path),
              let range = path.range(of: "/Documents/JoiPlay/") else { return path }
        return joiplay.appendingPathComponent(String(path[range.upperBound...])).path
    }

    static func bootstrap() throws {
        let fm = FileManager.default
        for dir in [configuration, gamesRoot, rtp, engines, runtimes, logs, backups, multipersistent] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // Lo que se puede regenerar no va a la copia de iCloud.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        for var dir in [engines, runtimes] { try dir.setResourceValues(values) }
    }
}
