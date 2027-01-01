import XCTest

/// Juega de verdad: abre «The Question» con cada motor de Ren'Py y comprueba que se ve y que
/// responde a los toques. `scripts/run_tests.sh` deja antes los juegos en la app.
final class PlayTests: XCTestCase {
    private let app = XCUIApplication()
    /// El motor ocupa el hilo principal y XCTest no puede esperar a que la app quede en reposo: ya
    /// en el juego, los toques van a la pantalla y el avance se lee en el registro.
    private let screen = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    func testScreens() throws {
        openApp()
        let card = app.buttons["Ajustes de Demo \(try versions()[0])"]
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        capture("1-juegos")
        card.tap()
        for (index, name) in ["Ajustes del juego", "Partidas guardadas", "Registros"].enumerated() {
            let row = app.buttons[name]
            if index == 0 { XCTAssertTrue(row.waitForExistence(timeout: 10)); capture("2-juego") }
            row.tap()
            // En el iPhone plegable el botón de volver y las pestañas están en una barra lateral.
            let back = app.buttons["BackButton"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 10))
            capture("\(index + 3)-\(name)")
            back.tap()
        }
        for (index, name) in ["Motores", "Ajustes"].enumerated() {
            app.buttons[name].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 10))
            capture("\(index + 6)-\(name)")
        }
    }

    func testEachEnginePlaysTheDemo() throws {
        for version in try versions() {
            XCTContext.runActivity(named: "Ren'Py \(version)") { _ in
                do { try play(version) } catch { XCTFail("Ren'Py \(version): \(error)") }
            }
            app.terminate()
        }
    }

    /// Gira el móvil en plena partida: el juego tiene que ocupar la pantalla y conservar las imágenes.
    func testRotatingKeepsThePicture() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        for version in try versions() {
            XCTContext.runActivity(named: "Girar con Ren'Py \(version)") { _ in
                do {
                    XCUIDevice.shared.orientation = .portrait
                    try setOrientation("any", of: version)
                    try start(version)
                    capture("\(version)-4-vertical")
                    XCUIDevice.shared.orientation = .landscapeLeft
                    sleep(3)
                    check(capture("\(version)-5-girado"), version)
                } catch { XCTFail("Ren'Py \(version): \(error)") }
            }
            app.terminate()
        }
    }

    /// El panel de dentro del juego: guardar, salir y abrir esa partida desde JoiPlay.
    func testPanelSavesAndQuits() throws {
        let all = try versions()
        for version in Set([all[0], all[all.count - 1]]).sorted() {
            XCTContext.runActivity(named: "Panel con Ren'Py \(version)") { _ in
                do { try saveAndQuit(version) } catch { XCTFail("Ren'Py \(version): \(error)") }
            }
            app.terminate()
        }
    }

    private func saveAndQuit(_ version: String) throws {
        let folder = try gameFolder(version)
        try setOrientation("portrait", of: version)
        try start(version)
        for phrase in 2...3 {
            screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            try waitForPhrases(phrase, of: version, timeout: 20)
        }
        try tapInGame("Panel de JoiPlay")
        capture("\(version)-panel-1")
        try tapInGame("Herramientas")
        capture("\(version)-panel-2-herramientas")
        try tapInGame("Guardado rápido")
        let save = folder.appendingPathComponent("saves/quick-1-LT1.save").path
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: save) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 15), .completed, "no se ha guardado la partida")
        try tapInGame("Panel de JoiPlay")
        try tapInGame("Herramientas")
        try tapInGame("Menú de trucos")
        sleep(1)
        capture("\(version)-panel-3-trucos")
        try tapInGame("Panel de JoiPlay")
        try tapInGame("Salir del juego")
        capture("\(version)-panel-4-salir")
        try tapInGame("Salir")
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 30), "la app sigue abierta")

        app.launch()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "salir desde el panel no es un cierre de golpe")
        app.buttons["Ajustes de Demo \(version)"].tap()
        app.buttons["Partidas guardadas"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Rápida 1'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        capture("\(version)-panel-5-partidas")
        forgetLog(of: version)
        row.tap()
        let log = try waitForPhrases(1, of: version, timeout: 60)
        sleep(3)
        capture("\(version)-panel-6-desde-la-partida")
        XCTAssertFalse(log.contains("PRUEBA etiqueta start\n"), "Ren'Py \(version): el juego ha empezado desde el principio")
    }

    private func tapInGame(_ button: String) throws {
        try tapInGame(app.buttons[button].firstMatch, button)
    }

    /// Toca algo que está encima del juego. Solo en vertical: ahí los puntos de la app y los de la
    /// pantalla del simulador son los mismos.
    private func tapInGame(_ element: XCUIElement, _ name: String, timeout: TimeInterval = 15) throws {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !element.exists {
            guard Date() < deadline else { capture("sin-\(name)"); throw Failure("no aparece «\(name)»") }
            usleep(300_000)
        }
        let frame = element.frame
        screen.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        sleep(1)
    }

    /// Muchos juegos preguntan el nombre y ponen vídeos: el teclado tiene que salir solo, el texto
    /// llegar al juego y el vídeo moverse.
    func testTypesANameAndPlaysAVideo() throws {
        for version in try versions() {
            XCTContext.runActivity(named: "Teclado y vídeo con Ren'Py \(version)") { _ in
                do { try typeAndWatch(version) } catch { XCTFail("Ren'Py \(version): \(error)") }
            }
            app.terminate()
        }
    }

    private func typeAndWatch(_ version: String) throws {
        try addScript(startingAt: "prueba_nombre", to: version, """
        image pelicula = Movie(play="prueba.webm", size=(1280, 720))

        label prueba_nombre:
            $ nombre = renpy.input("¿Cómo te llamas?", length=20)
            $ print("PRUEBA nombre " + nombre)
            scene pelicula
            "Hola, [nombre]."
            return
        """)
        try setOrientation("portrait", of: version)
        try openGame(version)
        for letter in ["a", "n", "a"] { try tapInGame(app.keys[letter], "tecla \(letter)", timeout: 90) }
        capture("\(version)-6-teclado")
        try tapInGame("Enter")
        try waitForLog(of: version, timeout: 15, "el nombre no ha llegado al juego") { $0.contains("PRUEBA nombre ana\n") }
        sleep(2)
        let first = capture("\(version)-7-video")
        sleep(1)
        let second = capture("\(version)-8-video")
        XCTAssertGreaterThan(first.bars, 5, "Ren'Py \(version): no se ven las barras de colores del vídeo")
        XCTAssertTrue(first.pixels != second.pixels, "Ren'Py \(version): el vídeo está parado")
    }

    /// Abrir un enlace deja el juego en segundo plano: al volver tiene que seguir donde estaba.
    func testLinksOpenAndTheGameComesBack() throws {
        for version in try versions() {
            XCTContext.runActivity(named: "Enlace con Ren'Py \(version)") { _ in
                do { try openLinkAndComeBack(version) } catch { XCTFail("Ren'Py \(version): \(error)") }
            }
            app.terminate()
        }
    }

    private func openLinkAndComeBack(_ version: String) throws {
        try addScript(startingAt: "prueba_enlace", to: version, """
        label prueba_enlace:
            scene bg lecturehall
            "Antes del enlace."
            $ renpy.open_url("https://example.com/")
            "Después del enlace."
            "Y sigue."
            return
        """)
        try start(version)
        screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20), "Ren'Py \(version): no se abre el enlace")
        sleep(2)
        capture("\(version)-9-enlace")
        app.activate()
        sleep(3)
        check(capture("\(version)-10-de-vuelta"), version)
        screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        try waitForPhrases(3, of: version, timeout: 20)
    }

    /// Hace que el juego empiece en otra etiqueta hasta que acabe la prueba.
    private func addScript(startingAt label: String, to version: String, _ text: String) throws {
        let script = try gameFolder(version).appendingPathComponent("game/zz_\(label).rpy")
        addTeardownBlock { for end in ["", "c"] { try? FileManager.default.removeItem(atPath: script.path + end) } }
        try """
        init python:
            config.label_overrides["start"] = "\(label)"

        \(text)

        """.write(to: script, atomically: true, encoding: .utf8)
    }

    /// Borra un script que el motor ya ha compilado y comprueba que la herramienta lo recupera.
    func testToolsDecompileWithEachEngine() throws {
        for version in try versions() {
            XCTContext.runActivity(named: "Descompilar con Ren'Py \(version)") { _ in
                do { try decompile(version) } catch { XCTFail("Ren'Py \(version): \(error)") }
            }
            app.terminate()
        }
    }

    private func decompile(_ version: String) throws {
        let script = try gameFolder(version).appendingPathComponent("game/script.rpy")
        guard FileManager.default.fileExists(atPath: script.path + "c") else { throw Failure("script.rpy no está compilado") }
        try FileManager.default.removeItem(at: script)

        openApp()
        let card = app.buttons["Ajustes de Demo \(version)"]
        guard card.waitForExistence(timeout: 20) else { throw Failure("no está en la biblioteca") }
        card.tap()
        let tool = app.buttons["Descompilar scripts"]
        for _ in 0..<4 where !tool.exists || !tool.isHittable { app.swipeUp() }
        tool.tap()
        app.alerts.buttons["Descompilar"].tap()
        // El motor lo hace al arrancar y después la app se cierra sola.
        guard app.wait(for: .notRunning, timeout: 120) else {
            capture("\(version)-3-sin-descompilar")
            throw Failure("la app no se ha cerrado")
        }
        let recovered = (try? String(contentsOf: script, encoding: .utf8)) ?? ""
        XCTAssertTrue(recovered.contains("label start:"), "Ren'Py \(version): script.rpy no es el esperado: \(recovered.prefix(300))")

        app.launch()
        let result = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS 'descompilado'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 20), "Ren'Py \(version): no se ve el resultado")
        capture("\(version)-3-descompilado")
    }

    /// Cada prueba cierra la app con un juego abierto, y en el siguiente arranque JoiPlay avisa de ello.
    private func openApp() {
        app.launch()
        let notice = app.alerts.buttons["Aceptar"]
        if notice.waitForExistence(timeout: 2) { notice.tap() }
    }

    /// Abre el juego y espera a que se vea la primera frase.
    private func start(_ version: String) throws {
        try openGame(version)
        // La primera vez se descomprime el motor y se compila el juego.
        try waitForPhrases(1, of: version, timeout: 180)
        sleep(3)
    }

    private func openGame(_ version: String) throws {
        openApp()
        let card = app.buttons["Jugar a Demo \(version)"]
        guard card.waitForExistence(timeout: 20) else { throw Failure("no está en la biblioteca") }
        forgetLog(of: version)
        card.tap()
    }

    /// Cambia cómo se gira la pantalla con este juego hasta que acabe la prueba.
    private func setOrientation(_ orientation: String, of version: String) throws {
        let settings = try gameFolder(version).appendingPathComponent("settings.json")
        let original = try Data(contentsOf: settings)
        addTeardownBlock { try? original.write(to: settings) }
        try JSONSerialization.data(withJSONObject: ["renpy": [
            "renpy_engine": ["string": version], "renpy_orientation": ["string": orientation],
        ]]).write(to: settings)
    }

    private func play(_ version: String) throws {
        try start(version)
        check(capture("\(version)-1-fondo"), version)
        for phrase in 2...6 {
            screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            try waitForPhrases(phrase, of: version, timeout: 20)
        }
        sleep(2)
        check(capture("\(version)-2-personaje"), version)
    }

    private func check(_ look: Look, _ version: String) {
        // Solo con el texto sobre negro hay unos 50 colores.
        XCTAssertGreaterThan(look.colors, 300, "Ren'Py \(version): no se ven las imágenes")
        // El juego es 16:9 y deja franjas negras, pero ocupa todo el ancho o todo el alto.
        XCTAssertGreaterThan(look.lit, 0.55, "Ren'Py \(version): el juego no ocupa la pantalla")
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    // MARK: - Datos de la app

    /// En el simulador, la carpeta de la app está junto a la de las pruebas.
    private func appData() throws -> URL {
        let containers = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders = try FileManager.default.contentsOfDirectory(at: containers, includingPropertiesForKeys: nil)
        guard let data = folders.first(where: {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("Documents/JoiPlay/games").path)
        }) else { throw Failure("no hay juegos de prueba: usa scripts/run_tests.sh") }
        return data
    }

    private func gameFolder(_ version: String) throws -> URL {
        try appData().appendingPathComponent("Documents/JoiPlay/games/demo-\(version)")
    }

    private func versions() throws -> [String] {
        let games = try appData().appendingPathComponent("Documents/JoiPlay/games").path
        return try FileManager.default.contentsOfDirectory(atPath: games)
            .filter { $0.hasPrefix("demo-") }.map { String($0.dropFirst(5)) }.sorted()
    }

    private func logFile(_ version: String) throws -> URL {
        try appData().appendingPathComponent("Library/Application Support/logs/demo-\(version)/renplay_session.log")
    }

    /// Con el registro de la sesión anterior parecería que el juego ya ha arrancado.
    private func forgetLog(of version: String) {
        try? FileManager.default.removeItem(at: logFile(version))
    }

    @discardableResult
    private func waitForPhrases(_ count: Int, of version: String, timeout: TimeInterval) throws -> String {
        try waitForLog(of: version, timeout: timeout, "no ha llegado a la frase \(count)") {
            $0.components(separatedBy: "PRUEBA frase").count > count
        }
    }

    /// Devuelve el registro hasta ese momento.
    @discardableResult
    private func waitForLog(of version: String, timeout: TimeInterval, _ problem: String,
                            until isReady: (String) -> Bool) throws -> String {
        let file = try logFile(version)
        let deadline = Date(timeIntervalSinceNow: timeout)
        var log = ""
        // No tiene sentido esperar más si la app se ha cerrado o el juego ha dado un error.
        while Date() < deadline, app.state != .notRunning, !log.contains("an uncaught exception occurred") {
            log = (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if isReady(log) { return log }
            usleep(300_000)
        }
        capture("\(version)-fallo")
        throw Failure("\(problem); app \(app.state.rawValue). Registro:\n\(log.suffix(1500))")
    }

    /// Una captura en miniatura.
    private struct Look {
        var pixels: [UInt32] = []

        private func channels(_ pixel: UInt32) -> [UInt32] { (0..<3).map { (pixel >> ($0 * 8)) & 0xFF } }
        var colors: Int { Set(pixels).count }
        /// Parte que no es negra.
        var lit: Double {
            Double(pixels.filter { channels($0).contains { $0 > 16 } }.count) / Double(max(pixels.count, 1))
        }
        /// Cuántos hay de los ocho colores básicos (negro, rojo, verde, amarillo…).
        var bars: Int {
            Set(pixels.map(channels).filter { $0.allSatisfy { $0 < 60 || $0 > 195 } }.map { $0.map { $0 > 195 } }).count
        }
    }

    @discardableResult
    private func capture(_ name: String) -> Look {
        let image = XCUIScreen.main.screenshot().image
        let attachment = XCTAttachment(image: image)
        attachment.name = name.replacingOccurrences(of: ".", with: "_")
        attachment.lifetime = .keepAlways
        add(attachment)

        let side = 64
        var pixels = [UInt32](repeating: 0, count: side * side)
        guard let source = image.cgImage, let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return Look() }
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        return Look(pixels: pixels)
    }
}
