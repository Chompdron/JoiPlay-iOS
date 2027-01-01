import XCTest

/// Juega de verdad: abre «The Question» con cada motor de Ren'Py y comprueba que se ve, que responde
/// a los toques y que sigue bien al volver de otra app. `scripts/run_tests.sh` deja antes los juegos en la app.
final class PlayTests: GameTestCase {
    func testScreens() throws {
        openApp()
        let card = app.buttons["Ajustes de Demo \(try versions()[0])"]
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        capture("1-juegos")
        card.tap()
        for (index, name) in ["Ajustes del juego", "Partidas guardadas", "Registros"].enumerated() {
            let row = app.buttons[name]
            if index == 0 { XCTAssertTrue(row.waitForExistence(timeout: 60)); capture("2-juego") }
            row.tap()
            // En el iPhone plegable el botón de volver y las pestañas están en una barra lateral.
            let back = app.buttons["BackButton"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 60))
            capture("\(index + 3)-\(name)")
            back.tap()
        }
        for (index, name) in ["Motores", "Ajustes"].enumerated() {
            app.buttons[name].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 60))
            capture("\(index + 6)-\(name)")
        }
    }

    /// Un juego se puede sacar de JoiPlay: con la app Archivos o empaquetado en un .jgp.
    func testOpensTheFolderAndExports() throws {
        let version = try versions()[0]
        // En un simulador nuevo, Archivos no conoce las carpetas de las apps hasta que se abre una vez.
        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        files.launch()
        sleep(5)
        files.terminate()

        openApp()
        let card = app.buttons["Ajustes de Demo \(version)"]
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        card.tap()

        let title = files.navigationBars.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "demo-\(version)")).firstMatch
        let content = files.cells.matching(NSPredicate(format: "label BEGINSWITH 'game, '")).firstMatch
        var opened = false
        for state in ["cerrada", "ya abierta"] where !opened {
            scrollAndTap("Abrir la carpeta en Archivos")
            XCTAssertTrue(files.wait(for: .runningForeground, timeout: 60), "no se abre la app Archivos")
            let deadline = Date(timeIntervalSinceNow: 60)
            while !opened, Date() < deadline {
                sleep(1)
                opened = title.exists || content.exists
            }
            print("PRUEBA carpeta en Archivos (\(state)): \(opened)")
            capture("11-archivos")
            app.activate()
        }
        XCTAssertTrue(opened, "Archivos no abre la carpeta del juego")

        scrollAndTap("Exportar el juego")
        let package = try appData().appendingPathComponent("tmp/export/demo-\(version).jgp")
        var size = -1
        let deadline = Date(timeIntervalSinceNow: 60)
        while Date() < deadline {
            sleep(2)
            let now = (try? FileManager.default.attributesOfItem(atPath: package.path))?[.size] as? Int ?? 0
            if now > 0, now == size { break }
            size = now
        }
        XCTAssertGreaterThan(size, 1_000_000, "no se ha exportado el juego")
        capture("12-exportar")
        let attachment = XCTAttachment(contentsOfFile: package)
        attachment.name = "demo"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func scrollAndTap(_ name: String) {
        let button = app.buttons[name]
        for _ in 0..<8 where !(button.exists && button.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(button.exists && button.isHittable, "no se ve «\(name)»")
        button.tap()
    }

    func testEachEnginePlaysTheDemo() throws {
        // Un iPad no deja que la app gire la pantalla: hay que girarlo a él.
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { XCUIDevice.shared.orientation = .portrait }
        for version in try versions() {
            XCTContext.runActivity(named: "Ren'Py \(version)") { _ in
                do { try play(version) } catch { XCTFail("Ren'Py \(version): \(error)") }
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
            tapScreen()
            try waitForPhrases(phrase, of: version, timeout: 60)
        }
        try tapInGame("Panel de JoiPlay")
        capture("\(version)-panel-1")
        try tapInGame("Herramientas")
        capture("\(version)-panel-2-herramientas")
        try tapInGame("Guardado rápido")
        let saves = folder.appendingPathComponent("saves").path
        func saved() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: saves)) ?? []).sorted() }
        let deadline = Date(timeIntervalSinceNow: 60)
        while !saved().contains("quick-1-LT1.save"), Date() < deadline { usleep(300_000) }
        XCTAssertTrue(saved().contains("quick-1-LT1.save"), "Ren'Py \(version): no está la partida; hay \(saved())")
        try tapInGame("Panel de JoiPlay")
        try tapInGame("Herramientas")
        try tapInGame("Menú de trucos")
        sleep(1)
        capture("\(version)-panel-3-trucos")
        try tapInGame("Panel de JoiPlay")
        try tapInGame("Salir del juego")
        capture("\(version)-panel-4-salir")
        try tapInGame("Salir")
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 60), "la app sigue abierta")

        app.launch()
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "salir desde el panel no es un cierre de golpe")
        app.buttons["Ajustes de Demo \(version)"].tap()
        app.buttons["Partidas guardadas"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Rápida 1'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 60))
        capture("\(version)-panel-5-partidas")
        forgetLog(of: version)
        row.tap()
        let log = try waitForPhrases(1, of: version, timeout: 60)
        sleep(3)
        capture("\(version)-panel-6-desde-la-partida")
        XCTAssertFalse(log.contains("PRUEBA etiqueta start\n"), "Ren'Py \(version): el juego ha empezado desde el principio")
    }

    /// Muchos juegos preguntan el nombre y ponen vídeos: el teclado tiene que salir solo, el texto
    /// llegar al juego y el vídeo moverse. Al girar el móvil, el juego tiene que llenar la pantalla y
    /// conservar las imágenes.
    func testTypesWatchesAndRotates() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        for version in try versions() {
            XCTContext.runActivity(named: "Teclado, vídeo y giro con Ren'Py \(version)") { _ in
                do { try typeWatchAndRotate(version) } catch { XCTFail("Ren'Py \(version): \(error)") }
            }
            app.terminate()
        }
    }

    private func typeWatchAndRotate(_ version: String) throws {
        XCUIDevice.shared.orientation = .portrait
        try addScript(startingAt: "prueba_nombre", to: version, """
        image pelicula = Movie(play="prueba.webm", size=(1280, 720))

        label prueba_nombre:
            $ nombre = renpy.input("¿Cómo te llamas?", length=20)
            $ print("PRUEBA nombre " + nombre)
            scene pelicula
            "Hola, [nombre]."
            scene bg lecturehall
            "Ahora gira el móvil."
            return
        """)
        try setOrientation("any", of: version)
        try openGame(version)
        try typeInGame("ana")
        capture("\(version)-6-teclado")
        try tapInGame("Enter")
        try waitForLog(of: version, timeout: 60, "el nombre no ha llegado al juego") { $0.contains("PRUEBA nombre ana\n") }
        sleep(2)
        let first = capture("\(version)-7-video")
        sleep(1)
        let second = capture("\(version)-8-video")
        XCTAssertGreaterThan(first.bars, 5, "Ren'Py \(version): no se ven las barras de colores del vídeo")
        XCTAssertTrue(first.pixels != second.pixels, "Ren'Py \(version): el vídeo está parado")
        tapScreen()
        try waitForPhrases(2, of: version, timeout: 60)
        sleep(1)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        check(capture("\(version)-9-girado"), version)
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
        guard card.waitForExistence(timeout: 60) else { throw Failure("no está en la biblioteca") }
        card.tap()
        let tool = app.buttons["Descompilar scripts"]
        for _ in 0..<4 where !tool.exists || !tool.isHittable { app.swipeUp() }
        tool.tap()
        app.alerts.buttons["Descompilar"].tap()
        // El motor lo hace al arrancar y después la app se cierra sola.
        guard app.wait(for: .notRunning, timeout: 120) else {
            capture("\(version)-10-sin-descompilar")
            throw Failure("la app no se ha cerrado")
        }
        let recovered = (try? String(contentsOf: script, encoding: .utf8)) ?? ""
        XCTAssertTrue(recovered.contains("label start:"), "Ren'Py \(version): script.rpy no es el esperado: \(recovered.prefix(300))")

        app.launch()
        let result = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS 'descompilado'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 60), "Ren'Py \(version): no se ve el resultado")
        capture("\(version)-10-descompilado")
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
        guard card.waitForExistence(timeout: 60) else { throw Failure("no está en la biblioteca") }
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
        let log = try waitForPhrases(1, of: version, timeout: 5)
        XCTAssertTrue(log.contains("PRUEBA tilde"), "Ren'Py \(version): no encuentra la imagen con tilde")
        XCTAssertTrue(log.contains("PRUEBA sin voces"), "Ren'Py \(version): pide las voces del sistema al arrancar")
        check(capture("\(version)-1-fondo"), version)
        for phrase in 2...6 {
            tapScreen()
            try waitForPhrases(phrase, of: version, timeout: 60)
        }
        sleep(2)
        check(capture("\(version)-2-personaje"), version)

        // La séptima frase abre un enlace y deja el juego en segundo plano. Al volver, sigue igual.
        tapScreen()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 60), "Ren'Py \(version): no se abre el enlace")
        sleep(2)
        app.activate()
        sleep(3)
        check(capture("\(version)-3-de-vuelta"), version)
        tapScreen()
        try waitForPhrases(8, of: version, timeout: 60)
    }

    private func check(_ look: Look, _ version: String) {
        // Solo con el texto sobre negro hay unos 50 colores.
        XCTAssertGreaterThan(look.colors, 300, "Ren'Py \(version): no se ven las imágenes")
        // El juego es 16:9 y deja franjas negras, pero ocupa todo el ancho o todo el alto.
        XCTAssertGreaterThan(look.lit, 0.55, "Ren'Py \(version): el juego no ocupa la pantalla")
    }

    // MARK: - Datos de la app

    private func gameFolder(_ version: String) throws -> URL {
        try appData().appendingPathComponent("Documents/JoiPlay/games/demo-\(version)")
    }

    private func versions() throws -> [String] {
        let games = try appData().appendingPathComponent("Documents/JoiPlay/games").path
        return try FileManager.default.contentsOfDirectory(atPath: games)
            .filter { $0.hasPrefix("demo-") }.map { String($0.dropFirst(5)) }.sorted()
    }

    private func logFile(_ version: String) throws -> URL {
        try logFile("renplay_session.log", of: "demo-\(version)")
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
        try waitForLog(try logFile(version), name: version, timeout: timeout, problem, until: isReady)
    }
}
