import Foundation
import RenPlayCore

/// Guarda un juego entero en un `.jgp`, el formato con el que JoiPlay lo pasa a otro dispositivo.
enum GameExporter {
    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("export", isDirectory: true)

    /// Bloquea el hilo hasta terminar. El archivo queda en la carpeta temporal hasta llamar a `clean()`.
    static func export(_ game: Game, progress: GameImporter.Progress) throws -> URL {
        clean()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let target = folder.appendingPathComponent("\(game.id).jgp")
            try write(game, to: ZipWriter(url: target), progress: progress)
            return target
        } catch {
            clean()
            throw error
        }
    }

    static func clean() {
        try? FileManager.default.removeItem(at: folder)
    }

    private static func write(_ game: Game, to zip: ZipWriter, progress: GameImporter.Progress) throws {
        // En la raíz del zip, que es donde los busca JoiPlay para Android.
        let manifest = JGPManifest(id: game.id, name: game.title, version: game.version ?? "", description: "",
                                   icon: "icon.png", executable: game.execFile ?? "", type: game.type)
        try zip.add("manifest.json", data: JSONEncoder().encode(manifest))
        var added: Set = ["manifest.json"]
        if let icon = game.iconURL.flatMap({ try? Data(contentsOf: $0) }) {
            try zip.add("icon.png", data: icon)
            added.insert("icon.png")
        }

        // `_tokens` guarda la clave con la que Ren'Py firma las partidas en este dispositivo: no se comparte.
        let files = GameImporter.files(in: game.folderURL).filter {
            !added.contains($0.path) && !$0.path.hasPrefix("_tokens/") && !$0.path.hasPrefix("_backups/")
        }
        let total = Double(max(files.reduce(0) { $0 + $1.size }, 1))
        var done = 0
        for file in files {
            // iOS separa las tildes de las letras en los nombres, y Android las distingue.
            try zip.add(file.path.precomposedStringWithCanonicalMapping, contentsOf: file.url) { count in
                done += count
                progress(Double(done) / total, file.path)
            }
        }
        try zip.finish()
    }
}
