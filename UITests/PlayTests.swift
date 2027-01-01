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
        let version = try XCTUnwrap(versions().last)
        let folder = try gameFolder(version)
        // En vertical, los puntos del juego y los de la pantalla del simulador son los mismos.
        try setOrientation("portrait", of: version)
        try start(version)
        for phrase in 2...3 {
            screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            try waitForPhrases(phrase, of: version, timeout: 20)
        }
        try tapInGame("Panel de JoiPlay")
        capture("panel-1")
        try tapInGame("Herramientas")
        capture("panel-2-herramientas")
        try tapInGame("Guardado rápido")
        let save = folder.appendingPathComponent("saves/quick-1-LT1.save").path
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in FileManager.default.fileExists(atPath: save) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 15), .completed, "no se ha guardado la partida")
        try tapInGame("Panel de JoiPlay")
        try tapInGame("Salir del juego")
        capture("panel-3-salir")
        try tapInGame("Salir")
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 30), "la app sigue abierta")

        app.launch()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "salir desde el panel no es un cierre de golpe")
        app.buttons["Ajustes de Demo \(version)"].tap()
        app.buttons["Partidas guardadas"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Rápida 1'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        capture("panel-4-partidas")
        row.tap()
        let log = try waitForPhrases(1, of: version, timeout: 60)
        sleep(3)
        capture("panel-5-desde-la-partida")
        XCTAssertFalse(log.contains("PRUEBA etiqueta start\n"), "el juego ha empezado desde el principio")
    }

    /// Toca un botón del panel, que está encima del juego.
    private func tapInGame(_ label: String) throws {
        let button = app.buttons[label].firstMatch
        let deadline = Date(timeIntervalSinceNow: 15)
        while !button.exists {
            guard Date() < deadline else { capture("sin-\(label)"); throw Failure("no está el botón «\(label)»") }
            usleep(300_000)
        }
        let frame = button.frame
        screen.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        sleep(1)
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
        openApp()
        let card = app.buttons["Jugar a Demo \(version)"]
        guard card.waitForExistence(timeout: 20) else { throw Failure("no está en la biblioteca") }
        card.tap()
        // La primera vez se descomprime el motor y se compila el juego.
        try waitForPhrases(1, of: version, timeout: 180)
        sleep(3)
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

    /// Devuelve el registro hasta ese momento.
    @discardableResult
    private func waitForPhrases(_ count: Int, of version: String, timeout: TimeInterval) throws -> String {
        let file = try appData()
            .appendingPathComponent("Library/Application Support/logs/demo-\(version)/renplay_session.log")
        let deadline = Date(timeIntervalSinceNow: timeout)
        var log = ""
        // No tiene sentido esperar más si la app se ha cerrado o el juego ha dado un error.
        while Date() < deadline, app.state != .notRunning, !log.contains("an uncaught exception occurred") {
            log = (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if log.components(separatedBy: "PRUEBA frase").count > count { return log }
            usleep(300_000)
        }
        capture("\(version)-fallo")
        throw Failure("no ha llegado a la frase \(count); app \(app.state.rawValue). Registro:\n\(log.suffix(1500))")
    }

    /// Colores distintos de una captura en miniatura y parte de ella que no es negra.
    private struct Look {
        var colors = 0
        var lit = 0.0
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
        let lit = pixels.filter { pixel in (0..<3).contains { (pixel >> ($0 * 8)) & 0xFF > 16 } }.count
        return Look(colors: Set(pixels).count, lit: Double(lit) / Double(pixels.count))
    }
}
