import WebKit
import XCTest
@testable import JoiPlayiOS

final class InputTests: TemporaryFolderTestCase {
    func testAndroidKeyCodes() throws {
        XCTAssertEqual(AndroidKey(code: 52)?.jsKey, "x")
        XCTAssertEqual(AndroidKey(code: 54)?.sdlKeycode, 122)
        XCTAssertEqual(AndroidKey(code: 7)?.sdlScancode, 39)
        XCTAssertEqual(AndroidKey(code: 8)?.sdlScancode, 30)
        XCTAssertEqual(AndroidKey(code: 66)?.jsKeyCode, 13)
        XCTAssertEqual(AndroidKey(code: 113)?.sdlKeycode, 0x4000_00E0)
        XCTAssertEqual(AndroidKey(code: 132)?.name, "F2")
        XCTAssertEqual(AndroidKey(code: 132)?.sdlScancode, 59)
        XCTAssertNil(AndroidKey(code: 9999))
        for code in AndroidKey.assignable { XCTAssertNotNil(AndroidKey(code: code), "\(code)") }
        for (key, value) in Settings.defaults().gamepad where key.contains("KeyCode") {
            XCTAssertNotNil(AndroidKey(code: try XCTUnwrap(value.intValue)), key)
        }
    }

    @MainActor
    func testInactivityClosesTheGameOnce() {
        func expired(_ monitor: InactivityMonitor, _ seconds: ClosedRange<Int>) -> [Int] {
            seconds.filter { monitor.expires(now: TimeInterval($0)) }
        }
        let monitor = InactivityMonitor(minutes: 5, now: 0)
        XCTAssertEqual(expired(monitor, 1...200), [])
        monitor.touch(now: 200)
        XCTAssertEqual(expired(monitor, 201...1000), [500])

        // El rato que la app pasa en segundo plano no cuenta.
        let paused = InactivityMonitor(minutes: 5, now: 0)
        XCTAssertEqual(expired(paused, 1...10), [])
        XCTAssertEqual(expired(paused, 5000...6000), [5300])

        XCTAssertEqual(expired(InactivityMonitor(minutes: Settings().screenTimeout, now: 0), 1...9000), [])
    }

    @MainActor
    func testGamepadZones() {
        let pad = VirtualGamepadView(settings: .defaults())
        pad.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
        pad.layoutIfNeeded()
        let center = CGPoint(x: 16 + 74, y: 390 - 16 - 74)
        XCTAssertEqual(pad.codes(at: CGPoint(x: center.x + 50, y: center.y), onDPad: true), [AndroidKey.right])
        XCTAssertEqual(pad.codes(at: CGPoint(x: center.x - 50, y: center.y - 50), onDPad: true), [AndroidKey.left, AndroidKey.up])
        XCTAssertEqual(pad.codes(at: center, onDPad: true), [])
        let buttonC = CGPoint(x: 844 - 16 - 27, y: 390 - 16 - 27)
        XCTAssertEqual(pad.codes(at: buttonC, onDPad: false), [46])
        XCTAssertNotNil(pad.hitTest(buttonC, with: nil))
        XCTAssertNil(pad.hitTest(CGPoint(x: 422, y: 100), with: nil), "Fuera de los botones el toque pasa al juego")
        pad.isHidden = true
        XCTAssertNil(pad.hitTest(buttonC, with: nil))
    }

    func testWebFilesIgnoreCaseAndStayInsideTheGame() throws {
        try write("www/Img/Fondo.PNG")
        let handler = GameSchemeHandler(folder: folder)
        XCTAssertEqual(handler.resolve("/www/img/fondo.png")?.lastPathComponent, "Fondo.PNG")
        XCTAssertNil(handler.resolve("/www/no.png"))
        XCTAssertNil(handler.resolve("/../secreto"))
    }

    @MainActor
    func testWebGameOpensAndReceivesKeys() async throws {
        try write("Mi juego #1.html", """
        <html><body><script>
        document.addEventListener('keydown', function(e) { document.title = 'tecla ' + e.keyCode + ' ' + e.key; });
        document.title = document.hasFocus() ? 'listo' : 'sin foco';
        </script></body></html>
        """)
        var game = Game(title: "Web", id: "web", folder: folder.path, type: "html")
        XCTAssertEqual(WebGameViewController.entryPath(for: game), "Mi juego #1.html")
        game.execFile = "Mi juego #1.html"
        let (controller, window) = try open(game)
        defer { window.isHidden = true }
        try await waitForTitle("listo", in: controller.webView)
        controller.sendKey(code: 52, down: true)
        try await waitForTitle("tecla 88 x", in: controller.webView)
    }

    /// El juego mira el teclado una vez por fotograma, y cada fotograma dura más que un toque corto.
    @MainActor
    func testShortKeysReachSlowWebGames() async throws {
        try write("index.html", """
        <html><body><script>
        var down = {}, before = {}, seen = '';
        document.addEventListener('keydown', function(e) { down[e.key] = true; });
        document.addEventListener('keyup', function(e) { down[e.key] = false; });
        function frame() {
          var start = performance.now();
          while (performance.now() - start < 150) {}
          for (var key in down) {
            if (down[key] && !before[key]) document.title = 'visto ' + (seen += key);
            before[key] = down[key];
          }
          requestAnimationFrame(frame);
        }
        document.title = 'listo';
        frame();
        </script></body></html>
        """)
        let (controller, window) = try open(Game(title: "Web", id: "web", folder: folder.path, type: "html"))
        defer { window.isHidden = true }
        try await waitForTitle("listo", in: controller.webView)
        controller.sendKey(code: 52, down: true)
        controller.sendKey(code: 52, down: false)
        try await waitForTitle("visto x", in: controller.webView)
        let keyboard = try XCTUnwrap(controller.view.subviews.compactMap { $0 as? KeyboardInputView }.first)
        keyboard.insertText("ll")
        try await waitForTitle("visto xll", in: controller.webView)
    }

    /// La ventana tiene que estar a la vista: si no, la página no dibuja fotogramas.
    @MainActor
    private func open(_ game: Game) throws -> (WebGameViewController, UIWindow) {
        let controller = WebGameViewController(
            request: RuntimeLaunchRequest(game: game, settings: .defaults()),
            page: WebGamePage(path: WebGameViewController.entryPath(for: game)))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        return (controller, window)
    }

    @MainActor
    private func waitForTitle(_ title: String, in webView: WKWebView) async throws {
        for _ in 0..<150 where webView.title != title { try await Task.sleep(for: .milliseconds(200)) }
        XCTAssertEqual(webView.title, title)
    }
}
