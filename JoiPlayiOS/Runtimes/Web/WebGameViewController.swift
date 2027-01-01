import UIKit
import WebKit

/// Página que abre `WebGameViewController`.
struct WebGamePage {
    /// Cada dominio tiene su propio almacenamiento.
    var host = "game"
    var path: String
    var userAgent: String?
    /// Lo que pone la app además de los archivos del juego, por su ruta en la página.
    var files: [String: Data] = [:]
    var folders: [String: URL] = [:]
}

/// Host WKWebView para los tipos html/rpgmmv/rpgmmz/construct/twine/electron/tyrano, y para los de Flash.
/// Sustituye a `HTMLActivity`/`TyranoActivity` + `shouldInterceptRequest` (html.a).
final class WebGameViewController: UIViewController, GameScreen, WKUIDelegate, WKNavigationDelegate {
    static let scheme = "joiplay"

    var onExit: (() -> Void)?

    private(set) var webView: WKWebView!
    private let request: RuntimeLaunchRequest
    private let page: WebGamePage
    private let handler: GameSchemeHandler
    private let keyboard = KeyboardInputView()
    private let inactivity: InactivityMonitor
    private var inactivityTimer: Timer?

    init(request: RuntimeLaunchRequest, page: WebGamePage) {
        self.request = request
        self.page = page
        handler = GameSchemeHandler(folder: request.game.folderURL, files: page.files, folders: page.folders)
        inactivity = InactivityMonitor(minutes: request.settings.screenTimeout)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        inactivityTimer?.invalidate()
        inactivityTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.inactivity.expires() else { return }
                self.onExit?()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        inactivityTimer?.invalidate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(handler, forURLScheme: Self.scheme)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let ucc = config.userContentController
        for asset in ["nwjsapi.js", "globals.js"] {
            if let url = Bundle.main.url(forResource: asset, withExtension: nil),
               let js = try? String(contentsOf: url, encoding: .utf8) {
                ucc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false))
            }
        }
        // En iOS la página solo tiene el foco después de tocarla, y lo pierde al salir el teclado. RPG Maker MZ
        // se para mientras no lo tiene.
        ucc.addUserScript(WKUserScript(source: "Document.prototype.hasFocus = () => true;",
                                       injectionTime: .atDocumentStart, forMainFrameOnly: false))
        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.customUserAgent = page.userAgent
        // Negro hasta que llega la página.
        webView.isOpaque = false
        webView.backgroundColor = .black
        view.addSubview(webView)
        addControls()

        if let url = Self.url(forPath: page.path, host: page.host) { webView.load(URLRequest(url: url)) }
    }

    /// Desde aquí, el fondo que la página no pinte es blanco, como en un navegador.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { webView.isOpaque = true }

    /// Página inicial relativa a la carpeta del juego. MV la trae en `www/`.
    static func entryPath(for game: Game) -> String {
        let fm = FileManager.default
        let candidates = [game.execFile, "www/index.html", "index.html"].compactMap { $0 }
        if let found = candidates.first(where: {
            !$0.isEmpty && fm.fileExists(atPath: game.folderURL.appendingPathComponent($0).path)
        }) { return found }
        let names = (try? fm.contentsOfDirectory(atPath: game.folder)) ?? []
        return names.sorted().first { ["html", "htm"].contains(($0 as NSString).pathExtension.lowercased()) }
            ?? "index.html"
    }

    /// Codifica espacios, `#`, `?` y demás caracteres que no valen tal cual en una URL.
    static func url(forPath path: String, host: String = "game") -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = "/" + path
        return components.url
    }

    // MARK: - Puente síncrono NWJSApi (patrón window.prompt)
    // JS: prompt("__joiplay__:<method>\u0001<json-args>") -> completionHandler(string)
    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor (String?) -> Void) {
        guard prompt.hasPrefix("__joiplay__:") else { completionHandler(defaultText); return }
        let payload = String(prompt.dropFirst("__joiplay__:".count))
        let parts = payload.split(separator: "\u{0001}", maxSplits: 1).map(String.init)
        let method = parts.first ?? ""
        let args = parts.count > 1 ? parts[1] : "[]"
        let game = request.game
        DispatchQueue.global(qos: .userInitiated).async {
            let result = NWJSBridge.shared.invoke(method: method, argsJSON: args, game: game)
            DispatchQueue.main.async { completionHandler(result) }
        }
    }

    // MARK: - Mando y salida

    private func addControls() {
        let controls = GameControlsView(game: request.game, settings: request.settings, onKey: { [weak self] code, down in
            self?.sendKey(code: code, down: down)
        }, actions: { [keyboard] in
            [KeyboardInputView.menuItem { _ = keyboard.isFirstResponder ? keyboard.resignFirstResponder() : keyboard.becomeFirstResponder() }]
        }, onExit: { [weak self] in self?.onExit?() })
        controls.onTouch = { [inactivity] in inactivity.touch() }
        controls.frame = view.bounds
        controls.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(controls)
        keyboard.onText = { [weak self] in self?.type($0) }
        keyboard.onDelete = { [weak self] in self?.tap(key: "Backspace", code: AndroidKey.backspace) }
        view.addSubview(keyboard)
    }

    func sendKey(code: Int, down: Bool) {
        if let key = AndroidKey(code: code) { send([down ? "keydown" : "keyup"], key: key.jsKey, known: key, queue: key.jsCode) }
    }

    /// Para los juegos que leen el teclado sin tener un campo de texto, como los de Flash.
    private func type(_ text: String) {
        for character in text {
            if character == "\n" { tap(key: "Enter", code: AndroidKey.enter) }
            else { tap(key: String(character), code: AndroidKey.code(for: character)) }
        }
    }

    private func tap(key: String, code: Int?) {
        send(["keydown", "keyup"], key: key, known: code.flatMap { AndroidKey(code: $0) }, queue: "texto")
    }

    /// Muchos juegos miran el teclado una vez por fotograma: una tecla no se suelta hasta que han pasado
    /// varios, por corto que sea el toque o lento que vaya el juego.
    /// - queue: lo de una misma cola sale por orden; lo de colas distintas, a la vez.
    private func send(_ types: [String], key: String, known: AndroidKey?, queue: String) {
        // Los juegos escuchan en `document`: el evento sale del elemento activo para que suba hasta él.
        let script = """
        const frames = async (count) => { while (count-- > 0) await new Promise(requestAnimationFrame); };
        const queues = window.joiplayKeys = window.joiplayKeys || {};
        for (const type of types) {
          queues[queue] = (queues[queue] || Promise.resolve()).then(async () => {
            const e = new KeyboardEvent(type, {key: key, code: code, bubbles: true, cancelable: true});
            Object.defineProperty(e, 'keyCode', {get: () => keyCode});
            Object.defineProperty(e, 'which', {get: () => keyCode});
            (document.activeElement || document.body || document).dispatchEvent(e);
            if (type == 'keydown') await Promise.all([frames(3), new Promise(done => setTimeout(done, 100))]);
            else await frames(2);
          });
        }
        """
        webView.callAsyncJavaScript(script, arguments: [
            "types": types, "key": key, "code": known?.jsCode ?? "", "keyCode": known?.jsKeyCode ?? 0, "queue": queue,
        ], in: nil, in: .page, completionHandler: nil)
    }
}

/// Sirve los archivos del juego a la página. Falta el equivalente a `html.a.i/j`
/// (patches.json, overrides.json, pixi5/, html/mv/).
final class GameSchemeHandler: NSObject, WKURLSchemeHandler {
    private let folder: URL
    private let files: [String: Data]
    private let folders: [String: URL]

    /// - files, folders: lo que se sirve además de la carpeta del juego, por su ruta en la página.
    init(folder: URL, files: [String: Data] = [:], folders: [String: URL] = [:]) {
        self.folder = folder.standardizedFileURL
        self.files = files
        self.folders = folders
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else { return }
        guard let data = contents(of: url.path),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                  "Content-Type": Self.mimeType(for: url.pathExtension.lowercased()),
                  "Content-Length": String(data.count),
                  "Access-Control-Allow-Origin": "*",
              ]) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func contents(of path: String) -> Data? {
        let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
        if let data = files[path.trimmingCharacters(in: ["/"])] { return data }
        var file = resolve(path)
        if parts.count == 2, let extra = folders[parts[0]] { file = GameSchemeHandler(folder: extra).resolve(parts[1]) }
        return file.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
    }

    /// iOS distingue mayúsculas en los nombres de archivo y Windows y Android no: si el archivo no
    /// existe tal cual, se busca sin distinguirlas. Nunca sale de la carpeta del juego.
    func resolve(_ path: String) -> URL? {
        let fm = FileManager.default
        var current = folder
        for part in path.split(separator: "/").map(String.init) where part != "." {
            guard part != ".." else { return nil }
            var next = current.appendingPathComponent(part)
            if !fm.fileExists(atPath: next.path) {
                guard let match = (try? fm.contentsOfDirectory(atPath: current.path))?
                    .first(where: { $0.caseInsensitiveCompare(part) == .orderedSame }) else { return nil }
                next = current.appendingPathComponent(match)
            }
            current = next
        }
        return current
    }

    static func mimeType(for ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "mp3": return "audio/mpeg"
        case "ogg": return "audio/ogg"
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "mp4": return "video/mp4"
        case "webm": return "video/webm"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "otf": return "font/otf"
        case "wasm": return "application/wasm"
        case "swf": return "application/x-shockwave-flash"
        default: return "application/octet-stream"
        }
    }
}
