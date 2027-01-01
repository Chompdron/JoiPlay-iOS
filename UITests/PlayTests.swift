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
        let script = try appData().appendingPathComponent("Documents/JoiPlay/games/demo-\(version)/game/script.rpy")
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

    private func play(_ version: String) throws {
        openApp()
        let card = app.buttons["Jugar a Demo \(version)"]
        guard card.waitForExistence(timeout: 20) else { throw Failure("no está en la biblioteca") }
        card.tap()
        // La primera vez se descomprime el motor y se compila el juego.
        try waitForPhrases(1, of: version, timeout: 180)
        sleep(4)
        let start = capture("\(version)-1-inicio")
        XCTAssertGreaterThan(start, 50, "Ren'Py \(version): la pantalla está vacía")
        for phrase in 2...4 {
            screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            try waitForPhrases(phrase, of: version, timeout: 20)
        }
        sleep(1)
        capture("\(version)-2-tras-tocar")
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

    private func versions() throws -> [String] {
        let games = try appData().appendingPathComponent("Documents/JoiPlay/games").path
        return try FileManager.default.contentsOfDirectory(atPath: games)
            .filter { $0.hasPrefix("demo-") }.map { String($0.dropFirst(5)) }.sorted()
    }

    private func waitForPhrases(_ count: Int, of version: String, timeout: TimeInterval) throws {
        let file = try appData()
            .appendingPathComponent("Library/Application Support/logs/demo-\(version)/renplay_session.log")
        let deadline = Date(timeIntervalSinceNow: timeout)
        var log = ""
        // No tiene sentido esperar más si la app se ha cerrado o el juego ha dado un error.
        while Date() < deadline, app.state != .notRunning, !log.contains("an uncaught exception occurred") {
            log = (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if log.components(separatedBy: "PRUEBA frase").count > count { return }
            usleep(300_000)
        }
        capture("\(version)-fallo")
        throw Failure("no ha llegado a la frase \(count); app \(app.state.rawValue). Registro:\n\(log.suffix(1500))")
    }

    /// Guarda una captura y devuelve cuántos colores distintos tiene en miniatura.
    @discardableResult
    private func capture(_ name: String) -> Int {
        let image = XCUIScreen.main.screenshot().image
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let side = 64
        var pixels = [UInt32](repeating: 0, count: side * side)
        guard let source = image.cgImage, let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return 0 }
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        return Set(pixels).count
    }
}
