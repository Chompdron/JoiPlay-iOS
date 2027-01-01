import Foundation
import RenPlayCore

/// Desempaqueta los .rpa sin abrir el motor. Sirve para los formatos habituales; los que inventa
/// cada juego solo los entiende su propio motor (`RenPyTool.unpack`).
enum RenPyArchives {
    struct Result: Equatable {
        var unpacked = 0
        var failed = 0
        /// Archivos .rpa con un formato desconocido.
        var unreadable: [String] = []
    }

    static func archives(in game: Game) -> [URL] {
        let folder = game.folderURL.appendingPathComponent("game", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // Ren'Py da prioridad al último por orden alfabético: así un parche tapa al original.
        return files.filter { $0.pathExtension.lowercased() == "rpa" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func unpack(_ game: Game, deletingArchives: Bool,
                       progress: @Sendable (Double, String) -> Void) -> Result {
        let fm = FileManager.default
        let folder = game.folderURL.appendingPathComponent("game", isDirectory: true)
        var result = Result()
        let archives = archives(in: game)
        for (index, url) in archives.enumerated() {
            guard let archive = try? RPAArchive(fileURL: url) else {
                result.unreadable.append(url.lastPathComponent)
                continue
            }
            let entries = archive.listEntries()
            var complete = true
            for (position, entry) in entries.enumerated() {
                let fraction = (Double(index) + Double(position) / Double(entries.count)) / Double(archives.count)
                progress(fraction, entry)
                do {
                    try autoreleasepool {
                        let target = folder.appendingPathComponent(try ArchiveExtractor.sanitizeRelativePath(entry))
                        // Un archivo suelto ya tiene prioridad sobre el empaquetado.
                        guard !fm.fileExists(atPath: target.path) else { return }
                        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try archive.readEntry(entry).write(to: target, options: .atomic)
                        result.unpacked += 1
                    }
                } catch {
                    result.failed += 1
                    complete = false
                }
            }
            if deletingArchives && complete { try? fm.removeItem(at: url) }
        }
        return result
    }
}
