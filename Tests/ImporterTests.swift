import RenPlayCore
import XCTest
@testable import JoiPlayiOS

final class ImporterTests: TemporaryFolderTestCase {
    private var imported: [Game] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        try Paths.bootstrap()
    }

    override func tearDownWithError() throws {
        for game in imported { try? FileManager.default.removeItem(at: game.folderURL) }
        try super.tearDownWithError()
    }

    private func importZip(named name: String, _ files: [String: String]) throws -> Game {
        let zip = folder.appendingPathComponent(name)
        try ArchiveExtractor.createZip(fromFiles: files.map { ($0.key, Data($0.value.utf8)) }, to: zip)
        let game = try GameImporter.importItem(at: zip) { _, _ in }
        imported.append(game)
        return game
    }

    func testImportsARenPyZipWithNestedFolders() throws {
        let game = try importZip(named: "MiNovela-1.2-pc.zip", [
            "MiNovela-1.2-pc/game/options.rpy": "define config.name = _(\"Mi Novela\")\ndefine config.version = \"1.2\"\n",
            "MiNovela-1.2-pc/game/script.rpy": "label start:\n    return\n",
            "MiNovela-1.2-pc/game/saves/1-1-LT1.save": "partida",
            "MiNovela-1.2-pc/renpy/__init__.py": "version_tuple = (8, 3, 2, 1)",
        ])
        XCTAssertEqual(game.type, "renpy")
        XCTAssertEqual(game.title, "Mi Novela")
        XCTAssertEqual(game.version, "1.2")
        XCTAssertEqual(game.folderURL.deletingLastPathComponent().standardizedFileURL, Paths.gamesRoot.standardizedFileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: game.folder + "/game/script.rpy"))
        XCTAssertEqual(SaveManager().listSaves(in: game.savesURL).map(\.filename), ["1-1-LT1.save"])
    }

    func testTwoGamesWithTheSameNameDoNotOverwriteEachOther() throws {
        let files = ["game/script.rpy": "label start:\n    return\n"]
        let first = try importZip(named: "Igual.zip", files)
        let second = try importZip(named: "Igual.zip", files)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertNotEqual(first.folder, second.folder)
    }

    func testImportsGamesOfASingleFile() throws {
        let movie = try write("Mi juego.swf", "FWS")
        var game = try GameImporter.importItem(at: movie) { _, _ in }
        imported.append(game)
        XCTAssertEqual(game.type, "flash")
        XCTAssertEqual(game.title, "Mi juego")
        XCTAssertTrue(FileManager.default.fileExists(atPath: game.folder + "/Mi juego.swf"))

        let header = [UInt32(0x4350_4447), 2, 4, 2, 0, 0].reduce(into: Data()) { data, value in
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        game = try GameImporter.importItem(at: try write("Aventura.pck", data: header)) { _, _ in }
        imported.append(game)
        XCTAssertEqual(game.type, "godot4")
        XCTAssertEqual(game.title, "Aventura")
    }

    func testImportsAJGPPackage() throws {
        let game = try importZip(named: "paquete.jgp", [
            "manifest.json": #"{"id":"mi.juego","name":"Mi juego","version":"3","description":"","icon":"icono.png","executable":"main.html","type":"html"}"#,
            "main.html": "<html></html>", "icono.png": "x",
        ])
        XCTAssertEqual(game.id, "mi.juego")
        XCTAssertEqual(game.title, "Mi juego")
        XCTAssertEqual(game.execFile, "main.html")
        XCTAssertEqual(game.iconURL?.lastPathComponent, "icono.png")
    }

    /// Cada programa guarda las tildes a su manera, y ningún archivo se puede quedar fuera.
    func testKeepsFilesWithAccentsInTheirNames() throws {
        func images(_ name: String, _ contents: String) throws -> [String] {
            let file = folder.appendingPathComponent(name)
            try XCTUnwrap(Data(base64Encoded: contents)).write(to: file)
            let game = try GameImporter.importItem(at: file) { _, _ in }
            imported.append(game)
            return try FileManager.default.contentsOfDirectory(atPath: game.folder + "/game/images").sorted()
        }
        // Hecho con 7-Zip.
        XCTAssertEqual(try images("tildes.7z", "N3q8ryccAASJ22kBKAAAAAAAAADqAAAAAAAAAD7nuSMBACN0aWxkZWphcG9ubGFiZWwgc3RhcnQ6DQogICAgcmV0dXJuDQoAAQQG"
            + "AAEJKAAHCwEAASEhAQAMJAAIDQMJBQUKAasA2vHwW6SK6Jbl7wAABQUOAcAZCwAAAAAAAAAAAAAAEYCRAGcAYQBtAGUAAABnAGEA"
            + "bQBlAC8AaQBtAGEAZwBlAHMAAABnAGEAbQBlAC8AaQBtAGEAZwBlAHMALwBhAPEAbwAuAHAAbgBnAAAAZwBhAG0AZQAvAGkAbQBh"
            + "AGcAZQBzAC8A5WUsZy4AcABuAGcAAABnAGEAbQBlAC8AcwBjAHIAaQBwAHQALgByAHAAeQAAABUWAQAQAAAAEAAAACAAAAAgAAAA"
            + "IAAAAAAA"), ["año.png", "日本.png"])
        // Hecho con Windows, que no usa UTF-8.
        XCTAssertEqual(try images("windows.zip", "UEsDBBQACAAIAMYcIV4AAAAAAAAAABoAAAAPACAAZ2FtZS9zY3JpcHQucnB5VVQNAAcEdDdrBHQ3awR0N2t1eAsAAQQAAAAABAAA"
            + "AADLSUxKzVEoLkksKrHi5VIAgqLUktKiPF4uAFBLBwjoluXvGgAAABoAAABQSwMEFAAIAAgAxhwhXgAAAAAAAAAABQAAABMAIABn"
            + "YW1lL2ltYWdlcy9hpG8ucG5nVVQNAAcEdDdrBHQ3awR0N2t1eAsAAQQAAAAABAAAAAArycxJSQUAUEsHCKsA2vEHAAAABQAAAFBL"
            + "AQIUAxQACAAIAMYcIV7oluXvGgAAABoAAAAPACAAAAAAAAAAAAC2gQAAAABnYW1lL3NjcmlwdC5ycHlVVA0ABwR0N2sEdDdrBHQ3"
            + "a3V4CwABBAAAAAAEAAAAAFBLAQIUAxQACAAIAMYcIV6rANrxBwAAAAUAAAATACAAAAAAAAAAAAC2gXcAAABnYW1lL2ltYWdlcy9h"
            + "pG8ucG5nVVQNAAcEdDdrBHQ3awR0N2t1eAsAAQQAAAAABAAAAABQSwUGAAAAAAIAAgC+AAAA3wAAAAAA"), ["año.png"])
    }

    func testAnExportedGameCanBeImportedAgain() throws {
        let game = try importZip(named: "Viaje.zip", [
            "game/script.rpy": "label start:\n    return\n", "game/vacio.txt": "", "saves/1-1-LT1.save": "partida",
        ])
        try Data("tilde".utf8).write(to: game.folderURL.appendingPathComponent("game/año.png"))
        let files = GameImporter.files(in: game.folderURL)
        XCTAssertEqual(files.count, 4)
        let keys = game.folderURL.appendingPathComponent("_tokens")
        try FileManager.default.createDirectory(at: keys, withIntermediateDirectories: true)
        try Data("signing-key".utf8).write(to: keys.appendingPathComponent("security_keys.txt"))
        let package = try GameExporter.export(game) { _, _ in }
        defer { GameExporter.clean() }
        XCTAssertEqual(package.lastPathComponent, "\(game.id).jgp")
        // Android distingue una ñ de una n con su tilde aparte.
        let names = try ArchiveExtractor.listZipEntries(at: package).map { Array($0.name.utf8) }
        XCTAssertTrue(names.contains(Array("game/a\u{F1}o.png".utf8)))
        XCTAssertFalse(names.contains(Array("_tokens/security_keys.txt".utf8)), "se exporta la clave de las partidas")

        let copy = try GameImporter.importItem(at: package) { _, _ in }
        imported.append(copy)
        XCTAssertNotEqual(copy.id, game.id)
        XCTAssertEqual(copy.title, game.title)
        XCTAssertEqual(copy.type, game.type)
        XCTAssertEqual(copy.version, game.version)
        for file in files {
            XCTAssertEqual(try Data(contentsOf: copy.folderURL.appendingPathComponent(file.path)),
                           try Data(contentsOf: file.url), file.path)
        }
    }

    func testWritesZipsOfMoreThanFourGigabytes() throws {
        // Con un límite de diez bytes, todo lo demás usa los campos de 64 bits.
        let url = folder.appendingPathComponent("grande.zip")
        let long = String(repeating: "largo ", count: 50)
        let zip = try ZipWriter(url: url, limit: 10)
        try zip.add("corto.txt", data: Data("corto".utf8))
        try zip.add("sub/largo.txt", contentsOf: try write("largo.txt", long))
        try zip.add("sub/final.txt", data: Data("final".utf8))
        try zip.finish()

        XCTAssertEqual(try ArchiveExtractor.readZipEntry(named: "sub/largo.txt", from: url), Data(long.utf8))
        XCTAssertEqual(try ArchiveExtractor.readZipEntry(named: "sub/final.txt", from: url), Data("final".utf8))
        // Con otra extensión lo lee el sistema, sin recurrir al lector de RenPlay.
        let other = folder.appendingPathComponent("grande.7z")
        try FileManager.default.copyItem(at: url, to: other)
        let target = folder.appendingPathComponent("extraído")
        try ArchiveExtractor.extractArchive(at: other, to: target)
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("sub/largo.txt")), Data(long.utf8))
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("corto.txt")), Data("corto".utf8))
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("sub/final.txt")), Data("final".utf8))
    }

    func testImportsAFolder() throws {
        try write("Carpeta/game/script.rpy", "label start:\n    return\n")
        let game = try GameImporter.importItem(at: folder.appendingPathComponent("Carpeta")) { _, _ in }
        imported.append(game)
        XCTAssertEqual(game.title, "Carpeta")
        XCTAssertTrue(exists("Carpeta/game/script.rpy"), "El original no se toca")
    }

    func testPatchesAreMergedIntoTheGame() throws {
        let game = try importZip(named: "Base.zip", [
            "game/script.rpy": "original", "game/tl/en/a.rpy": "en", "game/images/fondo.png": "x",
        ])
        func install(_ name: String, _ files: [String: String]) throws -> Int {
            let zip = folder.appendingPathComponent(name)
            try ArchiveExtractor.createZip(fromFiles: files.map { ($0.key, Data($0.value.utf8)) }, to: zip)
            return try GameImporter.installPatch(at: zip, into: game) { _, _ in }
        }
        func read(_ path: String) -> String? {
            try? String(contentsOf: game.folderURL.appendingPathComponent(path), encoding: .utf8)
        }
        // Con la carpeta game/, dentro de otra o suelta.
        XCTAssertEqual(try install("a.zip", ["Traduccion/game/tl/es/a.rpy": "es", "Traduccion/game/script.rpy": "nuevo"]), 2)
        XCTAssertEqual(read("game/script.rpy"), "nuevo")
        XCTAssertEqual(read("game/tl/es/a.rpy"), "es")
        XCTAssertEqual(read("game/tl/en/a.rpy"), "en", "Lo que no toca el parche se conserva")
        XCTAssertEqual(read("game/images/fondo.png"), "x")
        XCTAssertEqual(try install("b.zip", ["game/b.rpy": "b"]), 1)
        XCTAssertEqual(read("game/b.rpy"), "b")
        XCTAssertEqual(try install("solo-tl.zip", ["game/tl/fr/a.rpy": "fr"]), 1)
        XCTAssertEqual(read("game/tl/fr/a.rpy"), "fr")
        XCTAssertEqual(try install("sin-game.zip", ["Parche/tl/it/a.rpy": "it"]), 1)
        XCTAssertEqual(read("game/tl/it/a.rpy"), "it")
        // Solo los archivos.
        XCTAssertEqual(try install("c.zip", ["c.rpy": "c", "images/fondo.png": "y"]), 2)
        XCTAssertEqual(read("game/c.rpy"), "c")
        XCTAssertEqual(read("game/images/fondo.png"), "y")
        let loose = try write("suelto.rpy", "s")
        XCTAssertEqual(try GameImporter.installPatch(at: loose, into: game) { _, _ in }, 1)
        XCTAssertEqual(read("game/suelto.rpy"), "s")
    }

    func testRejectsEmptyAndUnknownFiles() throws {
        let file = try write("nota.txt")
        XCTAssertThrowsError(try GameImporter.importItem(at: file) { _, _ in })
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: Paths.gamesRoot.path).filter { $0.hasPrefix(".import") }
        XCTAssertEqual(leftovers, [])
    }

    func testFindsFoldersCopiedByHand() throws {
        let target = Paths.gamesRoot.appendingPathComponent("copiado-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: target.appendingPathComponent("game"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: target) }
        try Data("x".utf8).write(to: target.appendingPathComponent("game/script.rpy"))
        let found = GameImporter.newFolders(besides: []).map(\.lastPathComponent)
        XCTAssertTrue(found.contains(target.lastPathComponent))
        let known = GameImporter.describe(target, id: target.lastPathComponent)
        XCTAssertFalse(GameImporter.newFolders(besides: [known]).map(\.lastPathComponent).contains(target.lastPathComponent))
    }

    func testIdsAreValidFolderNames() {
        XCTAssertEqual(GameImporter.uniqueID(for: "../A/B: el regreso?"), "AB el regreso")
        XCTAssertEqual(GameImporter.uniqueID(for: "???"), "juego")
    }
}
