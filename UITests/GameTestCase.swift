import XCTest

/// Lo que comparten las pruebas que abren juegos. `scripts/run_tests.sh` los deja antes en la app.
class GameTestCase: XCTestCase {
    let app = XCUIApplication()
    /// El motor ocupa el hilo principal y XCTest no puede esperar a que la app quede en reposo: ya
    /// en el juego, los toques van a la pantalla y el avance se lee en el registro.
    let screen = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    /// Cada prueba cierra la app con un juego abierto, y en el siguiente arranque JoiPlay avisa de ello.
    func openApp() {
        app.launch()
        let notice = app.alerts.buttons["Aceptar"]
        if notice.waitForExistence(timeout: 2) { notice.tap() }
    }

    func tapInGame(_ button: String) throws {
        try tapInGame(app.buttons[button].firstMatch, button)
    }

    /// Toca algo que está encima del juego, cuando ha dejado de moverse. Solo en vertical: ahí los puntos
    /// de la app y los de la pantalla del simulador son los mismos.
    func tapInGame(_ element: XCUIElement, _ name: String, timeout: TimeInterval = 60,
                   when isReady: (CGRect) -> Bool = { _ in true }) throws {
        let deadline = Date(timeIntervalSinceNow: timeout)
        var frame = CGRect.null
        while true {
            // Con `exists` y `frame` son dos consultas, y entre una y otra puede desaparecer.
            if let now = try? element.snapshot().frame {
                let last = frame
                frame = now
                if isReady(frame), frame == last || Date() > deadline { break }
            }
            guard Date() < deadline else { capture("sin-\(name)"); throw Failure("no aparece «\(name)»") }
            usleep(300_000)
        }
        screen.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        sleep(1)
    }

    /// Escribe con el teclado del sistema, que tiene que haber salido ya.
    func typeInGame(_ text: String) throws {
        let middle = app.frame.midY
        for letter in text.map(String.init) {
            let key = app.keys.matching(NSPredicate(format: "label ==[c] %@", letter)).firstMatch
            // Recién salido el teclado, iOS 27.2 da a veces la posición dividida entre la escala de la pantalla.
            try tapInGame(key, "tecla \(letter)", timeout: 90) { $0.midY > middle }
        }
    }

    /// Toca el centro, para que el juego avance.
    func tapScreen() {
        screen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    // MARK: - Datos de la app

    /// En el simulador, la carpeta de la app está junto a la de las pruebas.
    func appData() throws -> URL {
        let containers = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders = try FileManager.default.contentsOfDirectory(at: containers, includingPropertiesForKeys: nil)
        guard let data = folders.first(where: {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("Documents/JoiPlay/games").path)
        }) else { throw Failure("no hay juegos de prueba: usa scripts/run_tests.sh") }
        return data
    }

    func logFile(_ name: String, of game: String) throws -> URL {
        try appData().appendingPathComponent("Library/Application Support/logs/\(game)/\(name)")
    }

    /// Devuelve el registro hasta ese momento.
    @discardableResult
    func waitForLog(_ file: URL, name: String, timeout: TimeInterval, _ problem: String,
                    until isReady: (String) -> Bool) throws -> String {
        let deadline = Date(timeIntervalSinceNow: timeout)
        var log = ""
        while true {
            log = (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if isReady(log) { return log }
            // No tiene sentido esperar más si la app se ha cerrado o el juego ha dado un error.
            guard Date() < deadline, app.state != .notRunning, !log.contains("an uncaught exception occurred") else { break }
            usleep(300_000)
        }
        capture("\(name)-fallo")
        throw Failure("\(problem); app \(app.state.rawValue). Registro:\n\(log.suffix(1500))")
    }

    // MARK: - Capturas

    /// Una captura en miniatura.
    struct Look {
        var pixels: [UInt32] = []

        func channels(_ pixel: UInt32) -> [UInt32] { (0..<3).map { (pixel >> ($0 * 8)) & 0xFF } }
        var colors: Int { Set(pixels).count }
        /// Parte que no es negra.
        var lit: Double {
            Double(pixels.filter { channels($0).contains { $0 > 16 } }.count) / Double(max(pixels.count, 1))
        }
        /// Parte que es más o menos de ese color básico.
        func share(red: Bool = false, green: Bool = false, blue: Bool = false) -> Double {
            let wanted = [red, green, blue]
            let matching = pixels.map(channels).filter { zip($0, wanted).allSatisfy { $1 ? $0 > 150 : $0 < 130 } }
            return Double(matching.count) / Double(max(pixels.count, 1))
        }
        /// Cuántos hay de los ocho colores básicos (negro, rojo, verde, amarillo…).
        var bars: Int {
            Set(pixels.map(channels).filter { $0.allSatisfy { $0 < 60 || $0 > 195 } }.map { $0.map { $0 > 195 } }).count
        }
    }

    @discardableResult
    func capture(_ name: String) -> Look {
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
