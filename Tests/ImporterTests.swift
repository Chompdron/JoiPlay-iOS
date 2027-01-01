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
