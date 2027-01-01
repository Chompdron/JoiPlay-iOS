import XCTest
@testable import JoiPlayiOS

/// Lo que hacen los motores de RPG Maker, Godot y Flash antes de abrir un juego.
final class EngineRuntimeTests: TemporaryFolderTestCase {
    private func game(_ type: String, execFile: String? = nil) -> Game {
        Game(title: "Prueba", id: "prueba", folder: folder.path, execFile: execFile, type: type)
    }

    // MARK: Godot

    private func bytes(_ values: [UInt32]) -> Data {
        values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    }

    private func pack(format: UInt32 = 2, _ major: UInt32, _ minor: UInt32, _ patch: UInt32 = 0, flags: UInt32 = 0) -> Data {
        Data("GDPC".utf8) + bytes([format, major, minor, patch, flags]) + Data(count: 64)
    }

    /// Un ejecutable con el paquete al final, seguido de su tamaño y de la marca.
    private func program(with pack: Data) -> Data {
        Data("MZ".utf8) + Data(count: 500) + pack + bytes([UInt32(pack.count), 0]) + Data("GDPC".utf8)
    }

    func testFindsTheGodotPack() throws {
        XCTAssertNil(GodotPack.find(in: folder))
        try write("instalador.exe", data: Data(count: 2000))
        try write("roto.pck")
        XCTAssertNil(GodotPack.find(in: folder))

        try write("Juego.exe", data: program(with: pack(3, 5, 2)))
        XCTAssertEqual(GodotPack.find(in: folder)?.version, "3.5.2")
        try write("extra.pck", data: pack(4, 1) + Data(count: 5000))
        XCTAssertEqual(GodotPack.find(in: folder)?.version, "4.1", "un .pck va antes que el ejecutable")
        try write("juego.pck", data: pack(4, 2))
        XCTAssertEqual(GodotPack.find(in: folder)?.version, "4.2", "el que se llama como el ejecutable va primero")
        XCTAssertEqual(GodotPack.find(in: folder, execFile: "extra.pck")?.version, "4.1")
    }

    func testDetectsGodotVersions() throws {
        try write("tres/Juego.exe", data: program(with: pack(format: 1, 3, 4)))
        try write("cuatro/juego.pck", data: pack(4, 3))
        XCTAssertEqual(EngineDetector.detect(folder: folder.appendingPathComponent("tres")), "godot3")
        XCTAssertEqual(EngineDetector.detect(folder: folder.appendingPathComponent("cuatro")), "godot4")
    }

    func testEncryptedPacks() throws {
        XCTAssertEqual(GodotPack(url: try write("a.pck", data: pack(4, 3, flags: 1)))?.isEncrypted, true)
        XCTAssertEqual(GodotPack(url: try write("b.pck", data: pack(4, 3, flags: 2)))?.isEncrypted, false)
        // En Godot 3 ese hueco está reservado.
        XCTAssertEqual(GodotPack(url: try write("c.pck", data: pack(format: 1, 3, 5, flags: 1)))?.isEncrypted, false)
    }

    func testEachGodotVersionHasAnEngine() throws {
        let expected: [(UInt32, UInt32, String?)] = [
            (2, 1, nil), (3, 0, "Godot36"), (3, 6, "Godot36"), (4, 0, "Godot44"), (4, 4, "Godot44"), (4, 5, "Godot48"),
            (4, 8, "Godot48"), (5, 0, nil),
        ]
        for (major, minor, name) in expected {
            let pack = try XCTUnwrap(GodotPack(url: try write("juego.pck", data: pack(major, minor))))
            XCTAssertEqual(GodotEngine.engine(for: pack)?.name, name, "\(major).\(minor)")
        }
    }

    func testDotNetGamesAreRejected() throws {
        XCTAssertFalse(GodotRuntime.usesDotNet(folder))
        try write("data_niveles/uno.json")
        XCTAssertFalse(GodotRuntime.usesDotNet(folder))
        try write("data_Juego_windows_x86_64/GodotSharp.dll")
        XCTAssertTrue(GodotRuntime.usesDotNet(folder))
    }

    func testGodotKeepsTheGameOverrides() {
        let text = GodotWorkspace.overrides(major: 4, log: URL(fileURLWithPath: "/a/godot.log"),
                                            own: "suelto=1\n[display]\nancho=2", compatibility: false)
        // Lo que no tiene sección tiene que ir antes que la primera.
        XCTAssertTrue(text.hasPrefix("_custom_features="))
        XCTAssertTrue(text.contains("suelto=1\n[display]\nancho=2"))
        XCTAssertTrue(text.contains("[debug]") && text.contains("log_path=\"/a/godot.log\""))
        XCTAssertFalse(text.contains("[rendering]"))
        XCTAssertTrue(GodotWorkspace.overrides(major: 3, log: folder, own: nil, compatibility: false).contains("[logging]"))
    }

    func testGodotCompatibilityWinsOverTheGame() throws {
        let game = "[rendering]\nrenderer/rendering_method=\"mobile\""
        let text = GodotWorkspace.overrides(major: 4, log: folder, own: game, compatibility: true)
        let (own, last) = (try XCTUnwrap(text.range(of: game)), try XCTUnwrap(text.range(of: "rendering_method=\"gl_compatibility\"")))
        XCTAssertLessThan(own.upperBound, last.lowerBound)
        XCTAssertTrue(text.contains("renderer/rendering_method.mobile=\"gl_compatibility\""))
        XCTAssertTrue(GodotWorkspace.overrides(major: 3, log: folder, own: nil, compatibility: true).contains("driver_name=\"GLES2\""))
    }

    func testGodotKeys() {
        XCTAssertEqual(GodotKey(androidCode: AndroidKey.enter)?.code, 5)
        XCTAssertEqual(GodotKey(androidCode: AndroidKey.enter)?.isSpecial, true)
        XCTAssertEqual(GodotKey(androidCode: 54)?.code, 90)
        XCTAssertEqual(GodotKey(androidCode: 54)?.isSpecial, false)
        XCTAssertEqual(GodotKey(androidCode: 142)?.code, 0x27)
        for code in AndroidKey.assignable { XCTAssertNotNil(GodotKey(androidCode: code), "\(code)") }
    }

    // MARK: RPG Maker

    private func rpgMaker(_ type: String, _ change: (inout Settings) -> Void = { _ in }) -> RGSSConfiguration {
        var settings = Settings.defaults()
        change(&settings)
        return RGSSConfiguration(game: game(type), settings: settings, rtpRoot: folder.appendingPathComponent("RTP"),
                                 userPatches: folder.appendingPathComponent("mis-parches.json"))
    }

    func testChoosesRuby() throws {
        XCTAssertEqual(rpgMaker("rpgmxp").ruby, .init(version: "18", isLegacy: true))
        XCTAssertEqual(rpgMaker("rpgmvx") { $0.rpg["useRuby18"] = .bool(false) }.ruby.version, "19")
        XCTAssertEqual(rpgMaker("rpgmvxace").ruby.version, "19")
        XCTAssertEqual(rpgMaker("mkxp-z").ruby, .init(version: "31", isLegacy: false))
        try write("x64-msvcrt-ruby310.dll")
        XCTAssertEqual(rpgMaker("rpgmxp").ruby, .init(version: "31", isLegacy: false))
        XCTAssertEqual(rpgMaker("rpgmxp") { $0.others[RGSSConfiguration.rubyKey] = .string("19") }.ruby.version, "19")
    }

    func testFindsTheRTP() throws {
        try write("Game.ini", "[Game]\r\nRTP=RPGVXAce\r\nLibrary=System\\RGSS301.dll\r\n")
        XCTAssertEqual(rpgMaker("rpgmvxace").missingRTP, "RPGVXAce")
        XCTAssertNil(rpgMaker("rpgmvxace").overlay["RTP"])
        try write("RTP/RPGVXAce/Graphics/a.png")
        XCTAssertNil(rpgMaker("rpgmvxace").missingRTP)
        let paths = try XCTUnwrap(rpgMaker("rpgmvxace").overlay["RTP"] as? [String])
        XCTAssertEqual(paths.map { URL(fileURLWithPath: $0).lastPathComponent }, ["RPGVXAce"])
        // En Android los archivos están dentro de `app`.
        try write("RTP/RPGXP/app/Graphics/a.png")
        XCTAssertEqual((rpgMaker("rpgmxp").overlay["RTP"] as? [String])?.first?.hasSuffix("RPGXP/app"), true)
    }

    func testTheGameKeepsItsOwnRPGMakerOptions() throws {
        try write("mkxp.json", "{ // con comentarios\n \"defScreenW\": 1024, \"patches\": [\"propio\"], }")
        try write("patch/a.txt")
        try write("patches.json")
        let overlay = rpgMaker("rpgmxp").overlay
        XCTAssertEqual(overlay["defScreenW"] as? Int, 0)
        XCTAssertNil(overlay["defScreenH"])
        XCTAssertEqual((overlay["patches"] as? [String])?.first, "propio")
        XCTAssertEqual((overlay["patches"] as? [String])?.count, 2)
        XCTAssertEqual((overlay["scriptPatches"] as? [String])?.count, 1)
        XCTAssertNil(overlay["fontScale"], "el valor de Android no sirve para todos los juegos")
        XCTAssertTrue(JSONSerialization.isValidJSONObject(overlay))
    }

    // MARK: Flash

    func testChoosesTheMovie() throws {
        XCTAssertNil(RuffleRuntime.movie(in: folder))
        try write("nivel1.swf", String(repeating: "x", count: 500))
        try write("cargador.swf")
        XCTAssertEqual(RuffleRuntime.movie(in: folder), "nivel1.swf")
        try write("Cargador.exe")
        XCTAssertEqual(RuffleRuntime.movie(in: folder), "cargador.swf")
        XCTAssertEqual(RuffleRuntime.movie(in: folder, execFile: "nivel1.swf"), "nivel1.swf")
    }

    @MainActor func testFlashPageLoadsTheMovieFromItsFolder() throws {
        try write("juegos/mi juego.swf")
        let request = RuntimeLaunchRequest(game: game("flash"), settings: .defaults())
        let page = WebGamePage.ruffle(movie: "juegos/mi juego.swf", request: request)
        let html = String(decoding: try XCTUnwrap(page.files[page.path]), as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        XCTAssertTrue(html.contains("\"url\":\"joiplay://\(page.host)/juegos/mi%20juego.swf\""), html)
        XCTAssertTrue(html.contains("\"base\":\"joiplay://\(page.host)/juegos/\""), html)
        XCTAssertEqual(WebGamePage.configuration(for: .defaults())["scale"] as? String, "showAll")
    }

    // MARK: Motores de la app

    func testTheAppCarriesEveryEngine() {
        for name in ["RGSS", "Godot36", "Godot44", "Godot48", "PurismCore5", "PurismCore6"] {
            XCTAssertNotNil(NativeEngine.url(of: name), name)
        }
        XCTAssertNotNil(RuffleRuntime.folder)
        // Las pruebas pueden llevar solo algunas versiones de Ren'Py.
        XCTAssertEqual(BuiltInPlugins.all.filter { !$0.available && !$0.name.hasPrefix("Ren'Py") }.map(\.name), [])
        XCTAssertEqual(RenPyEnvironment.live2D(forEngine: "7.8.7"), "PurismCore5")
        XCTAssertEqual(RenPyEnvironment.live2D(forEngine: "8.4.1"), "PurismCore5")
        XCTAssertEqual(RenPyEnvironment.live2D(forEngine: "8.5.3"), "PurismCore6")
        XCTAssertEqual(RenPyEnvironment.live2D(forEngine: "8.10.0"), "PurismCore6")
    }
}
