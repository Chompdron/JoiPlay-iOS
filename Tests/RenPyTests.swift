import RenPlayCore
import XCTest
@testable import JoiPlayiOS

final class RenPyTests: TemporaryFolderTestCase {
    private var game: Game { Game(title: "Demo", id: "demo", folder: folder.path, type: "renpy") }

    private func engine(_ version: String) -> EngineInfo {
        EngineInfo(id: version, version: version, frameworkName: "", pythonVersion: "", sdlVersion: "SDL2", engineArchive: "")
    }

    // MARK: Motores

    func testBundledEnginesMatchTheGameVersion() throws {
        let catalog = RenPyEngineCatalog.bundled
        XCTAssertFalse(catalog.engines.isEmpty, "La app no lleva motores")
        let newest = try XCTUnwrap(catalog.engines.first).version
        // GitHub Actions prueba los demás motores en una app con solo dos versiones de Ren'Py.
        for (line, expectedMajor) in [("(7, 4, 11, 2266)", "7."), ("(8, 3, 2, 24090902)", "8.")]
        where catalog.engines.contains(where: { $0.version.hasPrefix(expectedMajor) }) {
            try write("renpy/__init__.py", "version_tuple = \(line)")
            let chosen = try XCTUnwrap(catalog.engine(for: folder, preferred: nil)).version
            XCTAssertTrue(chosen.hasPrefix(expectedMajor), "\(line) -> \(chosen)")
        }
        XCTAssertEqual(catalog.engine(for: folder, preferred: newest)?.version, newest)
        XCTAssertNotNil(catalog.engine(for: folder, preferred: "0.0.0"), "Una versión que ya no está no impide jugar")
    }

    func testScriptsTravelInsideTheApp() {
        for name in ["engine_main.py", "99renplay_overrides.rpy", "99joiplay_settings.rpy", "xde.rpy", "xun1.rpy",
                     "xun2.rpy", "xun3.rpy", "patches.json", "unrpyc/decompiler/__init__.py"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: RenPyTool.resource(name).path), name)
        }
    }

    func testGamesOnlyOpenWebLinks() {
        XCTAssertEqual(GameLink.url(from: " https://www.patreon.com/juego ")?.absoluteString, "https://www.patreon.com/juego")
        XCTAssertEqual(GameLink.url(from: "discord.gg/abc")?.absoluteString, "https://discord.gg/abc")
        XCTAssertNotNil(GameLink.url(from: "mailto:autor@example.com"))
        for text in ["", "file:///var/mobile/x.txt", "tel:112", "joiplay://juego"] {
            XCTAssertNil(GameLink.url(from: text), text)
        }
    }

    // MARK: Ajustes

    func testDefaultOptionsMatchAndroid() {
        let settings = Settings.defaults()
        let environment = RenPyEnvironment.variables(for: settings, engine: "8.6.2", patches: nil)
        XCTAssertEqual(environment["JOIPLAY_AUTOSAVE"], "0")
        XCTAssertEqual(environment["JOIPLAY_CHEATS"], "1")
        XCTAssertEqual(environment["RENPY_GL_VSYNC"], "1")
        XCTAssertEqual(environment["RENPY_RENDERER"], .some(nil))
        XCTAssertEqual(environment["RENPY_RECOMPILE"], .some(nil))
        XCTAssertEqual(RenPyEnvironment.variant(for: settings), "medium tablet touch")
        XCTAssertEqual(RenPyEnvironment.orientation(for: settings), .landscape)
    }

    func testOptionsReachTheEngine() {
        var settings = Settings.defaults()
        for option in RenPyOption.android { settings.renpy[option.key] = .bool(!option.defaultValue) }
        settings.renpy["renpy_orientation"] = .string("portrait")
        let environment = RenPyEnvironment.variables(for: settings, engine: "8.6.2", patches: folder)
        XCTAssertEqual(environment["JOIPLAY_AUTOSAVE"], "1")
        XCTAssertEqual(environment["JOIPLAY_CHEATS"], "0")
        XCTAssertEqual(environment["RENPY_GL_VSYNC"], "0")
        XCTAssertEqual(environment["RENPY_RENDERER"], "gles")
        XCTAssertEqual(environment["RENPY_RECOMPILE"], "1")
        XCTAssertEqual(environment["RENPY_PATCHPATH"], folder.path)
        XCTAssertEqual(RenPyEnvironment.variant(for: settings), "small phone touch")
        XCTAssertEqual(RenPyEnvironment.orientation(for: settings).bridgeMode, 3)
    }

    func testSafeModeDisablesCheats() {
        var settings = Settings.defaults()
        settings.renpy["renpy_safe_mode"] = .bool(true)
        XCTAssertEqual(RenPyEnvironment.variables(for: settings, engine: "8.6.2", patches: nil)["JOIPLAY_CHEATS"], "0")
    }

    // MARK: Herramientas

    func testDecompilerMatchesTheEngine() {
        let expected = ["7.8.7": "xun1.rpy", "8.0.3": "xun2.rpy", "8.3.7": "xun2.rpy", "8.4.1": "xun3.rpy", "8.6.2": "xun3.rpy"]
        for (version, script) in expected {
            XCTAssertEqual(RenPyTool.decompile.script(for: engine(version)), script, version)
            XCTAssertEqual(RenPyTool.unpack.script(for: engine(version)), "xde.rpy")
        }
    }

    func testToolHelpersAreRemoved() throws {
        try write("game/script.rpy")
        try RenPyTool.decompile.install(in: game, engine: engine("8.3.7"))
        XCTAssertTrue(exists("game/xun.rpy"))
        RenPyTool.removeHelpers(from: game)
        XCTAssertFalse(exists("game/xun.rpy"))
        XCTAssertTrue(exists("game/script.rpy"))
        XCTAssertNotNil(RenPyTool.takeLastResult())
        XCTAssertNil(RenPyTool.takeLastResult(), "El resultado solo se enseña una vez")
    }

    func testToolSummaries() {
        XCTAssertEqual(RenPyTool.summary(of: .unpack, title: "X", log: "a\nJoiPlay: unpacked 12 files, 0 failed\nb"),
                       "Se han desempaquetado 12 archivos de «X».")
        XCTAssertEqual(RenPyTool.summary(of: .decompile, title: "X", log: "Decompiled a\n\nFailed at decompiling b\nDecompiled c"),
                       "Se han descompilado 2 archivos de «X». Con 1 no se ha podido.")
        XCTAssertEqual(RenPyTool.summary(of: .decompile, title: "X", log: "OK a\nERROR b\n"),
                       "Se ha descompilado 1 archivo de «X». Con 1 no se ha podido.")
        XCTAssertTrue(RenPyTool.summary(of: .unpack, title: "X", log: "").hasPrefix("No se ha podido"))
    }

    // MARK: Archivos .rpa

    /// RPA-3.0 generado con Python 3 y protocolo 2, como rpatool: extra/hola.txt («hola»), script.rpyc
    /// («datos») y extra/partido.txt («ñandu», con el principio guardado en el índice).
    private let archive = Data(base64Encoded: "UlBBLTMuMCAwMDAwMDAwMDAwMDAwMDJkIDEyMzRhYmNkCmhvbGFkYXRvc2R1eNprYKotZNCI4GNgYEitKClK1M/Iz0nUK6koKWSMLWTyer/aRMjrJJBIjo9PKs3MKcnMi4/nSqosSS3mKmTWDCpkaS9kTYzgBmovTi7KLCjRKyqoTC5kiy1k93oN0nsCSGQAFXEkRgjC7ShILCrJTMkHW8MZW8jl9Qyk9DTYmuT8lNTkYq7UPBCDq5A7gg2o7XDzoY2JeYU8YE5OItAVhoW8bYV8QYX87YUCiaV6AIkPQT8=")!

    func testUnpacksWithoutTheEngine() throws {
        try write("game/archivo.rpa", data: archive)
        try write("game/script.rpyc", "suelto")
        let result = RenPyArchives.unpack(game, deletingArchives: false) { _, _ in }
        XCTAssertEqual(result, RenPyArchives.Result(unpacked: 2, failed: 0, unreadable: []))
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("game/extra/hola.txt"), encoding: .utf8), "hola")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("game/extra/partido.txt"), encoding: .utf8), "ñandu")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("game/script.rpyc"), encoding: .utf8), "suelto")
        XCTAssertTrue(exists("game/archivo.rpa"))
    }

    func testDeletesArchivesOnlyWhenRead() throws {
        try write("game/archivo.rpa", data: archive)
        try write("game/raro.rpa", "FORMATO-PROPIO 123")
        try write("game/nota_rpa.txt")
        let result = RenPyArchives.unpack(game, deletingArchives: true) { _, _ in }
        XCTAssertEqual(result, RenPyArchives.Result(unpacked: 3, failed: 0, unreadable: ["raro.rpa"]))
        XCTAssertFalse(exists("game/archivo.rpa"))
        XCTAssertTrue(exists("game/raro.rpa"))
        XCTAssertTrue(exists("game/nota_rpa.txt"))
    }
}
