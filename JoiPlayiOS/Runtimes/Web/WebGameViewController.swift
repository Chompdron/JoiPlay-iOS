import UIKit
import WebKit

/// Host WKWebView para los tipos html/rpgmmv/rpgmmz/construct/twine/electron/tyrano.
/// Sustituye a `HTMLActivity`/`TyranoActivity` + `shouldInterceptRequest` (html.a).
final class WebGameViewController: UIViewController, GameScreen, WKUIDelegate, WKNavigationDelegate {
    static let scheme = "joiplay"

    var onExit: (() -> Void)?

    private(set) var webView: WKWebView!
    private let request: RuntimeLaunchRequest
    private let handler: GameSchemeHandler
    private let inactivity: InactivityMonitor
    private var inactivityTimer: Timer?

    init(request: RuntimeLaunchRequest) {
        self.request = request
        handler = GameSchemeHandler(folder: request.game.folderURL)
        inactivity = InactivityMonitor(minutes: request.settings.screenTimeout)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = TouchReportingView()
        root.onTouch = { [weak self] in self?.inactivity.touch() }
        view = root
    }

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
        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.customUserAgent = request.game.type == "rpgmmz"
            ? "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/80.0.3987.163 Safari/537.36"
            : "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) NWjs/0.32.0 Chrome/61.0.3163.100 Safari/537.36"
        view.addSubview(webView)
        addGamepad()
        addExitButton()

        let entry = Self.entryPath(for: request.game)
        if let url = Self.url(forPath: entry) { webView.load(URLRequest(url: url)) }
    }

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
    static func url(forPath path: String) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "game"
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

    private func addGamepad() {
        guard request.settings.gamepad["hideGamepad"]?.boolValue != true else { return }
        let pad = VirtualGamepadView(settings: request.settings)
        pad.onKey = { [weak self] code, down in self?.sendKey(code: code, down: down) }
        pad.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pad)
        NSLayoutConstraint.activate([
            pad.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            pad.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            pad.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            pad.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
    }

    private func addExitButton() {
        let button = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in self?.confirmExit() })
        button.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        button.accessibilityLabel = "Salir del juego"
        button.tintColor = UIColor(white: 1, alpha: 0.6)
        button.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(button)
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            button.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 4),
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    private func confirmExit() {
        let alert = UIAlertController(title: "¿Salir de \(request.game.title)?",
                                      message: "Se pierde lo que no hayas guardado.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        alert.addAction(UIAlertAction(title: "Salir", style: .destructive) { [weak self] _ in self?.onExit?() })
        present(alert, animated: true)
    }

    /// Los juegos escuchan en `document`: el evento sale del elemento activo para que suba hasta él.
    func sendKey(code: Int, down: Bool) {
        guard let key = AndroidKey(code: code) else { return }
        let script = """
        (function() {
          var e = new KeyboardEvent(type, {key: key, code: code, bubbles: true, cancelable: true});
          Object.defineProperty(e, 'keyCode', {get: function() { return keyCode; }});
          Object.defineProperty(e, 'which', {get: function() { return keyCode; }});
          (document.activeElement || document.body || document).dispatchEvent(e);
        })();
        """
        webView.callAsyncJavaScript(script, arguments: [
            "type": down ? "keydown" : "keyup", "key": key.jsKey, "code": key.jsCode, "keyCode": key.jsKeyCode,
        ], in: nil, in: .page, completionHandler: nil)
    }
}

/// Sirve los archivos del juego a la página. Falta el equivalente a `html.a.i/j`
/// (patches.json, overrides.json, pixi5/, html/mv/).
final class GameSchemeHandler: NSObject, WKURLSchemeHandler {
    private let folder: URL

    init(folder: URL) {
        self.folder = folder.standardizedFileURL
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else { return }
        guard let file = resolve(url.path), let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                  "Content-Type": Self.mimeType(for: file.pathExtension.lowercased()),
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
        default: return "application/octet-stream"
        }
    }
}

/// Avisa de cada toque sin quedárselo.
private final class TouchReportingView: UIView {
    var onTouch: (() -> Void)?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        onTouch?()
        return super.hitTest(point, with: event)
    }
}
