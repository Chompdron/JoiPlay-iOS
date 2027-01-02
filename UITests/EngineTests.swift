import XCTest

/// Un juego mínimo con cada motor que no es Ren'Py (`scripts/make_engine_games.py`): empieza en verde,
/// se pone en azul con un botón del mando y después pide que se escriba algo.
final class EngineTests: GameTestCase {
    /// Los tres intérpretes de Ruby. Los dos primeros juegos son como los hace RPG Maker, y el tercero,
    /// como los adaptados a mkxp.
    func testRPGMaker() throws {
        for (id, ruby) in [("rpg-xp", "1.8"), ("rpg-ace", "1.9"), ("rpg-mkxp", "3.1")] {
            try each(id) {
                let log = try logFile("rpgmaker.log", of: id)
                let text = try start(id, log: log)
                XCTAssertTrue(text.contains("PRUEBA listo \(ruby)"), "\(id): no usa Ruby \(ruby)")
                try turnBlue(id, log: log)

                // El juego pide un nombre: el teclado sale solo.
                try typeInGame("ana")
                try waitForName(id, log: log)

                XCUIDevice.shared.orientation = .landscapeLeft
                sleep(3)
                let look = capture("\(id)-3-girado")
                XCTAssertGreaterThan(look.share(blue: true), 0.2, "\(id): no se ve al girar el móvil")
                XCUIDevice.shared.orientation = .portrait
                sleep(2)
                try quitFromMenu(id)
            }
        }
    }

    /// Un fallo del juego se tiene que poder leer, con la pista de lo que falta.
    func testRPGMakerShowsErrors() throws {
        let id = "rpg-error"
        try each(id) {
            try open(id)
            let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'PRUEBA de error'")).firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 60), "no se ve el error")
            capture("\(id)-1-aviso")
            XCTAssertTrue(text.label.contains("JoiPlay/RTP/RPGXP"), "no explica que falta el RTP: \(text.label)")
            // Al tocar fuera de un aviso, XCTest lo cierra antes por su cuenta.
            app.alerts.buttons["Cerrar"].firstMatch.tap()
            try checkQuit(id)
        }
    }

    /// Los tres motores, con un .pck suelto y con uno dentro del ejecutable. Las texturas están en el
    /// formato de los juegos para ordenador.
    func testGodot() throws {
        for id in ["godot-36", "godot-44", "godot-48"] {
            try each(id) {
                let log = try logFile("godot.log", of: id)
                try start(id, log: log)
                try turnBlue(id, log: log)
                let saved = try appData().appendingPathComponent("Documents/JoiPlay/games/\(id)/saves/partida.txt")
                XCTAssertEqual(try? String(contentsOf: saved, encoding: .utf8), "guardado", "\(id): no guarda en su carpeta")

                try typeInGame("ana")
                capture("\(id)-3-teclado")
                if id == "godot-48" {
                    try quitFromMenu(id)
                } else {
                    // Al aceptar el nombre, el juego se cierra él mismo.
                    let accept = app.keyboards.buttons.matching(NSPredicate(format: "identifier ==[c] 'return' OR label ==[c] 'return'"))
                    try tapInGame(accept.firstMatch, "Intro")
                    try waitForName(id, log: log)
                    try checkQuit(id)
                }
            }
        }
    }

    func testFlash() throws {
        let id = "flash"
        try each(id) {
            try open(id)
            try waitForColor(id, "1-verde") { $0.share(green: true) }
            try press("Botón L")
            try waitForColor(id, "2-azul") { $0.share(blue: true) }
            // En un Mac saturado, iOS pierde a veces la conexión con su propio teclado y lo cierra
            // (`_UIRemoteKeyboards queue_failedConnection:`): se vuelve a abrir, como haría cualquiera.
            for attempt in 1...3 {
                try tapInGame("Menú del juego")
                try tapInGame("Teclado")
                do { try typeInGame("a"); break } catch { if attempt == 3 { throw error } }
            }
            try waitForColor(id, "3-rojo") { $0.share(red: true) }
            // Ruffle funciona en una página web: al salir se vuelve a la biblioteca.
            try tapInGame("Menú del juego")
            try tapInGame("Salir del juego")
            try tapInGame("Salir sin guardar")
            XCTAssertTrue(app.navigationBars["JoiPlay"].waitForExistence(timeout: 60), "no vuelve a la biblioteca")
        }
    }

    /// La textura del modelo es verde, y el fondo, negro.
    func testLive2D() throws {
        let games = try appData().appendingPathComponent("Documents/JoiPlay/games").path
        let ids = try FileManager.default.contentsOfDirectory(atPath: games).filter { $0.hasPrefix("live2d-") }.sorted()
        XCTAssertFalse(ids.isEmpty)
        for id in ids {
            try each(id) {
                let log = try logFile("renplay_session.log", of: id)
                try open(id)
                try waitForLog(log, name: id, timeout: 180, "el juego no ha empezado") { $0.contains("PRUEBA frase") }
                sleep(2)
                let look = capture("\(id)-modelo")
                XCTAssertGreaterThan(look.share(green: true), 0.01, "\(id): no se ve el modelo")
            }
        }
    }

    // MARK: - Pasos

    private func each(_ id: String, _ work: () throws -> Void) throws {
        XCTContext.runActivity(named: id) { _ in
            do { try work() } catch { XCTFail("\(id): \(error)") }
        }
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    private func open(_ id: String) throws {
        openApp()
        let card = app.buttons["Jugar a Prueba \(id)"]
        for _ in 0..<12 where !(card.exists && card.isHittable) { app.swipeUp(velocity: .slow) }
        guard card.exists else { capture("\(id)-sin-juego"); throw Failure("no está en la biblioteca") }
        try? FileManager.default.removeItem(at: try appData().appendingPathComponent("Library/Application Support/logs/\(id)"))
        card.tap()
    }

    @discardableResult
    private func start(_ id: String, log: URL) throws -> String {
        try open(id)
        let text = try waitForLog(log, name: id, timeout: 90, "el juego no ha empezado") { $0.contains("PRUEBA listo") }
        try waitForColor(id, "1-verde") { $0.share(green: true) }
        return text
    }

    private func turnBlue(_ id: String, log: URL) throws {
        try press("Botón L")
        try waitForLog(log, name: id, timeout: 60, "el mando no llega al juego") { $0.contains("PRUEBA tecla") }
        try waitForColor(id, "2-azul") { $0.share(blue: true) }
    }

    private func waitForName(_ id: String, log: URL) throws {
        try waitForLog(log, name: id, timeout: 60, "el nombre no ha llegado al juego") { $0.lowercased().contains("prueba nombre ana") }
    }

    /// El juego mira el teclado una vez por fotograma: hay que mantener el botón un momento.
    private func press(_ button: String) throws {
        let element = app.buttons[button].firstMatch
        guard element.waitForExistence(timeout: 60) else { capture("sin-\(button)"); throw Failure("no aparece «\(button)»") }
        let frame = element.frame
        screen.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY)).press(forDuration: 0.4)
    }

    private func waitForColor(_ id: String, _ name: String, _ share: (Look) -> Double) throws {
        let deadline = Date(timeIntervalSinceNow: 60)
        var look = capture("\(id)-\(name)-primera")
        while share(look) < 0.15 {
            guard Date() < deadline else { throw Failure("no se ve el color esperado en «\(name)»") }
            sleep(2)
            look = capture("\(id)-\(name)")
        }
    }

    private func quitFromMenu(_ id: String) throws {
        try tapInGame("Menú del juego")
        capture("\(id)-4-menu")
        try tapInGame("Salir del juego")
        try tapInGame("Salir sin guardar")
        try checkQuit(id)
    }

    /// Los motores nativos no se pueden descargar: la app se cierra, y no es un cierre de golpe.
    private func checkQuit(_ id: String) throws {
        guard app.wait(for: .notRunning, timeout: 60) else { capture("\(id)-sigue-abierta"); throw Failure("la app sigue abierta") }
        app.launch()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "\(id): salir del juego no es un cierre de golpe")
    }
}
