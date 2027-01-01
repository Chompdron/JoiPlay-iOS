import Foundation
import RenPlayCore

/// Copia juegos a `Documents/JoiPlay/games/<id>` desde un archivo comprimido o una carpeta.
enum GameImporter {
    typealias Progress = @Sendable (Double, String) -> Void

    enum ImportError: LocalizedError {
        case empty(String)

        var errorDescription: String? {
            switch self {
            case .empty(let name): return "«\(name)» está vacío."
            }
        }
    }

    /// Solo para extraer la portada: el resto de la biblioteca de RenPlay no se usa.
    private static let covers = LibraryStore(rootDir: Paths.applicationSupport.appendingPathComponent("covers"))

    /// Bloquea el hilo hasta terminar. Lanza `ArchiveError.encryptedArchive` o
    /// `.wrongArchivePassword` si hace falta otra contraseña.
    static func importItem(at url: URL, password: String? = nil, progress: @escaping Progress) throws -> Game {
        try withContents(of: url, password: password, progress: progress) { staging in
            let root = gameRoot(in: staging)
            guard !visibleItems(in: root).isEmpty else { throw ImportError.empty(url.lastPathComponent) }
            let manifest = jgpManifest(in: root)
            var name = ArchiveExtractor.stripArchiveExtension(from: url.lastPathComponent)
            if ["swf", "pck", "exe"].contains(url.pathExtension.lowercased()) { name = url.deletingPathExtension().lastPathComponent }
            let suggestedTitle = manifest?.name ?? RenPyVersionDetector.parseGameName(in: root) ?? name
            let id = uniqueID(for: manifest?.id ?? suggestedTitle)
            let folder = Paths.gameFolder(id)
            try FileManager.default.moveItem(at: root, to: folder)
            return describe(folder, id: id, suggestedTitle: suggestedTitle, manifest: manifest)
        }
    }

    /// Copia un parche, una traducción o un mod encima del juego y devuelve cuántos archivos eran.
    /// La app Archivos no sirve para esto: sustituye las carpetas enteras en vez de combinarlas.
    static func installPatch(at url: URL, into game: Game, password: String? = nil,
                             progress: @escaping Progress) throws -> Int {
        let scripts = game.folderURL.appendingPathComponent("game", isDirectory: true)
        // Un .rpy, .rpyc o .rpa suelto va directamente con los del juego.
        if ["rpy", "rpyc", "rpym", "rpymc", "rpa"].contains(url.pathExtension.lowercased()) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            try replace(scripts.appendingPathComponent(url.lastPathComponent), with: url)
            return 1
        }
        return try withContents(of: url, password: password, progress: progress) { staging in
            func exists(_ name: String, in folder: URL) -> Bool {
                FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path)
            }
            var root = ArchiveExtractor.locateGameRoot(inside: staging)
            var target = game.folderURL
            if !exists("game", in: root) {
                root = staging
                if game.isRenPy { target = scripts }
                // Se entra en la carpeta que envuelve el parche, pero no en las que ya son del juego.
                while let wrapper = onlyFolder(in: root), wrapper.lastPathComponent != "tl",
                      !exists(wrapper.lastPathComponent, in: target) { root = wrapper }
            }

            let files = Self.files(in: root)
            guard !files.isEmpty else { throw ImportError.empty(url.lastPathComponent) }
            for file in files { try replace(target.appendingPathComponent(file.path), with: file.url) }
            return files.count
        }
    }

    /// Todos los archivos de una carpeta, con su ruta dentro de ella.
    static func files(in root: URL) -> [(url: URL, path: String, size: Int)] {
        let base = root.standardizedFileURL.pathComponents.count
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        let items = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)
        var files: [(url: URL, path: String, size: Int)] = []
        while let file = items?.nextObject() as? URL {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let path = file.standardizedFileURL.pathComponents.dropFirst(base)
            guard path.first != "__MACOSX" else { continue }
            files.append((file, path.joined(separator: "/"), values.fileSize ?? 0))
        }
        return files
    }

    /// Ficha de un juego que ya está en la carpeta de juegos.
    static func describe(_ folder: URL, id: String, suggestedTitle: String? = nil, manifest: JGPManifest? = nil) -> Game {
        let manifest = manifest ?? jgpManifest(in: folder)
        let type = manifest?.type ?? EngineDetector.detect(folder: folder)
        let isRenPy = type.hasPrefix("renpy")
        if isRenPy { adoptDesktopSaves(in: folder) }
        // En el manifiesto todos los campos son obligatorios: los que no se saben van vacíos.
        func filled(_ value: String?) -> String? { value?.isEmpty == false ? value : nil }
        let packagedIcon = filled(manifest?.icon).flatMap {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) ? $0 : nil
        }
        return Game(
            title: suggestedTitle ?? manifest?.name ?? RenPyVersionDetector.parseGameName(in: folder) ?? folder.lastPathComponent,
            id: id,
            folder: folder.path,
            execFile: filled(manifest?.executable),
            icon: packagedIcon ?? icon(in: folder, isRenPy: isRenPy),
            version: filled(manifest?.version) ?? (isRenPy ? RenPyVersionDetector.parseGameVersion(in: folder, fallbackName: suggestedTitle) : nil),
            type: type,
            date: Int64(Date().timeIntervalSince1970 * 1000),
            playCount: 0
        )
    }

    /// Carpetas que el usuario ha copiado a mano con la app Archivos y aún no están en la biblioteca.
    static func newFolders(besides games: [Game]) -> [URL] {
        let known = Set(games.map { $0.folderURL.standardizedFileURL.path })
        return visibleItems(in: Paths.gamesRoot).filter { url in
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && !known.contains(url.standardizedFileURL.path)
                && !visibleItems(in: url).isEmpty
        }
    }

    // MARK: - Detalles

    /// Descomprime el archivo, o copia la carpeta, en un sitio temporal que se borra al terminar.
    private static func withContents<T>(of url: URL, password: String?, progress: @escaping Progress,
                                        _ work: (URL) throws -> T) throws -> T {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        let staging = Paths.gamesRoot.appendingPathComponent(".import-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        // El coordinador descarga antes los archivos que solo están en iCloud u otra nube.
        var coordinationError: NSError?
        var result: Swift.Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { source in
            result = Swift.Result { try unpack(source, to: staging, password: password, progress: progress) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
        return try work(staging)
    }

    private static func replace(_ target: URL, with file: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.copyItem(at: file, to: target)
    }

    private static func unpack(_ source: URL, to staging: URL, password: String?, progress: @escaping Progress) throws {
        let isFolder = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let fileExtension = source.pathExtension.lowercased()
        if isFolder {
            progress(0, "Copiando la carpeta…")
            try FileManager.default.copyItem(at: source, to: staging)
        } else if fileExtension == "swf" || GodotPack(url: source) != nil {
            // Juegos de un solo archivo: los de Flash y los de Godot.
            progress(0, source.lastPathComponent)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: staging.appendingPathComponent(source.lastPathComponent))
        } else if fileExtension == "jgp" {
            // Un .jgp es un zip con otro nombre.
            try ArchiveExtractor.extractZip(at: source, to: staging, password: password, progress: progress)
        } else {
            try ArchiveExtractor.extractArchive(at: source, to: staging, password: password, progress: progress)
        }
    }

    /// Los zip suelen traer el juego dentro de una o varias carpetas: se baja hasta llegar a él.
    static func gameRoot(in folder: URL) -> URL {
        let renpy = ArchiveExtractor.locateGameRoot(inside: folder)
        if FileManager.default.fileExists(atPath: renpy.appendingPathComponent("game").path),
           LibraryStore.isValidRenPyGame(at: renpy) { return renpy }
        var current = folder
        while let wrapper = onlyFolder(in: current), wrapper.lastPathComponent != "www" { current = wrapper }
        return current
    }

    /// La única carpeta que hay dentro, si no hay nada más.
    private static func onlyFolder(in folder: URL) -> URL? {
        let items = visibleItems(in: folder)
        guard items.count == 1, (try? items[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return nil }
        return items[0]
    }

    private static func visibleItems(in folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return items.filter { $0.lastPathComponent != "__MACOSX" }
    }

    private static func jgpManifest(in folder: URL) -> JGPManifest? {
        (try? Data(contentsOf: folder.appendingPathComponent("manifest.json")))
            .flatMap { try? JSONDecoder().decode(JGPManifest.self, from: $0) }
    }

    private static func icon(in folder: URL, isRenPy: Bool) -> String? {
        if isRenPy, let cover = covers.extractCoverIfNeeded(in: folder) { return cover }
        return ["www/icon/icon.png", "icon/icon.png", "icon.png"].first {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }

    /// Ren'Py para ordenador deja una copia de las partidas en `game/saves`, que en móvil se ignora.
    /// Se copian a la carpeta de partidas de JoiPlay si todavía está vacía.
    private static func adoptDesktopSaves(in folder: URL) {
        let fm = FileManager.default
        let source = folder.appendingPathComponent("game/saves", isDirectory: true)
        let target = folder.appendingPathComponent("saves", isDirectory: true)
        let saves = visibleItems(in: source).filter {
            $0.pathExtension == "save" || $0.lastPathComponent == "persistent"
        }
        guard !saves.isEmpty, visibleItems(in: target).isEmpty else { return }
        try? fm.createDirectory(at: target, withIntermediateDirectories: true)
        for save in saves { try? fm.copyItem(at: save, to: target.appendingPathComponent(save.lastPathComponent)) }
    }

    /// El id también es el nombre de la carpeta.
    static func uniqueID(for name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._- "))
        let clean = String(name.unicodeScalars.filter(allowed.contains))
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let base = clean.isEmpty ? "juego" : String(clean.prefix(80))
        var id = base
        var number = 2
        while FileManager.default.fileExists(atPath: Paths.gameFolder(id).path) {
            id = "\(base) \(number)"
            number += 1
        }
        return id
    }
}
