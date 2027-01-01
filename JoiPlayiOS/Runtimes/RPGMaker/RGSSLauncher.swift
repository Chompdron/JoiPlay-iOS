import CRenPlayBridge
import UIKit

/// Abre un juego de RPG Maker con mkxp-z. El motor pone su propia ventana y ocupa el hilo principal
/// hasta que se sale del juego; entonces la app se cierra.
@MainActor
final class RGSSLauncher {
    /// Los avisos del motor son funciones de C, que no pueden guardar a quién avisan.
    private static var current: RGSSLauncher?

    private let engine: RGSSEngine
    private let configuration: RGSSConfiguration
    private let stage = GameStage()
    private let inactivity: InactivityMonitor
    private var overlay: RGSSOverlayWindow?
    private var timer: Timer?

    private var game: Game { configuration.game }

    /// No vuelve nunca: o la app se cierra al salir del juego, o lanza un error.
    static func launch(_ configuration: RGSSConfiguration) async throws -> Never {
        let launcher = try RGSSLauncher(configuration)
        current = launcher
        try await launcher.launch()
    }

    private init(_ configuration: RGSSConfiguration) throws {
        self.configuration = configuration
        inactivity = InactivityMonitor(minutes: configuration.settings.screenTimeout)
        engine = try RGSSEngine()
    }

    private func launch() async throws -> Never {
        let log = game.logsURL.appendingPathComponent("rpgmaker.log")
        NativeEngine.captureOutput(in: log)
        try configure(log: log)

        // El puente de Ren'Py pone la ventana de SDL en la escena de la app, pero sus gestos no van aquí.
        renplay_configure_gestures(0, 0, 0, 0, 0, 0, 0)
        renplay_capture_window_scene()
        stage.showSplash(for: game, status: "RPG Maker")
        await GameStage.rotate(to: configuration.orientation)
        throw await GameStage.runOnMainLoop { [self] in run() }
    }

    private func configure(log: URL) throws {
        let fm = FileManager.default
        let state = game.runtimeURL
        let fonts = configuration.rtpRoot.appendingPathComponent("Fonts", isDirectory: true)
        for folder in [state, fonts, game.savesURL] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }

        let settings = configuration.settings
        func flag(_ value: Bool) -> String { value ? "1" : "0" }
        try engine.set("mkxp_setDebugLogPath", log.path)
        let ruby = configuration.ruby
        try engine.set("mkxp_setSetting", "rubyVersion", ruby.version)
        try engine.set("mkxp_setSetting", "syntaxTransform", ruby.isLegacy ? "legacy" : "modern")
        try engine.set("mkxp_setSetting", "joiplayCompat", "1")
        try engine.set("mkxp_setSetting", "inGameKeyboard",
                       flag(settings.others[RGSSConfiguration.inGameKeyboardKey]?.boolValue == true))
        try engine.set("mkxp_setSetting", "networkEnabled",
                       flag(settings.others[RGSSConfiguration.networkKey]?.boolValue == true))
        let overlay = try JSONSerialization.data(withJSONObject: configuration.overlay)
        try engine.set("mkxp_setConfigOverlayJSON", String(decoding: overlay, as: UTF8.self))
        try engine.set("mkxp_setManagedConfigDir", state.path)
        try engine.set("mkxp_setUserDataDirectory", game.savesURL.path)
        try engine.set("mkxp_setSharedFontsDirectory", fonts.path)
        try engine.placeAtTop()
        engine.call("mkxp_resetSessionState")

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        try engine.set("mkxp_setLauncherIdentity", "JoiPlay", version)
        try engine.set("mkxp_setGameControllerCaptureEnabled", true)
        try engine.set("mkxp_setTouchMouseEnabled", true)
        try engine.set("mkxp_setCheatsEnabled", settings.rpg["cheats"]?.boolValue == true)

        try engine.onNotice("mkxp_setFrameRenderedCallback") { _ in RGSSLauncher.onMain { $0.stage.dismissSplash(animated: true) } }
        try engine.onText("mkxp_setErrorMessageCallback") { text, _ in
            let message = text.map { String(cString: $0) } ?? ""
            RGSSLauncher.onMain { $0.showError(message) }
        }
        try engine.onText("mkxp_setInfoMessageCallback") { text, _ in
            let message = text.map { String(cString: $0) } ?? ""
            RGSSLauncher.onMain { $0.showNotice(message) }
        }
        try engine.onMode("mkxp_setTextInputModeCallback") { active, _ in
            RGSSLauncher.onMain { $0.overlay?.setKeyboard(visible: active != 0) }
        }
        try engine.set("mkxp_setGamePath", game.folder)
    }

    /// Solo vuelve si el motor no ha podido arrancar.
    private func run() -> Error {
        stage.hideAppWindows()
        installOverlayWhenReady()
        RunningGame.begin(game.title)
        do {
            let debug = configuration.settings.rpg["debug"]?.boolValue == true
            _ = try engine.run(["JoiPlay"] + (debug ? ["debug"] : []))
            NativeEngine.exitApp()
        } catch {
            RunningGame.end()
            timer?.invalidate()
            stage.restoreApp()
            return error
        }
    }

    private nonisolated static func onMain(_ work: @escaping @MainActor (RGSSLauncher) -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { if let current { work(current) } } }
    }

    // MARK: - Controles

    private func installOverlayWhenReady() {
        let timer = Timer(timeInterval: 0.2, repeats: true) { [self] _ in
            MainActor.assumeIsolated {
                if overlay == nil, renplay_has_sdl_window() != 0, let scene = GameStage.scene { installOverlay(in: scene) }
                if inactivity.expires() { quit() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func installOverlay(in scene: UIWindowScene) {
        let controls = GameControlsView(game: game, settings: configuration.settings, onKey: { [engine] code, down in
            if let key = AndroidKey(code: code) { engine.key(key.sdlScancode, down: down) }
        }, actions: { [weak self] in self?.menuItems() ?? [] }, onExit: { [weak self] in self?.quit() })
        controls.onTouch = { [inactivity] in inactivity.touch() }

        let window = RGSSOverlayWindow(windowScene: scene, controls: controls)
        window.onText = { [weak self] in self?.type($0) }
        window.onDelete = { [weak self] in self?.tap(AndroidKey.backspace) }
        window.onSafeArea = { [engine] insets in
            engine.setSafeArea(top: Float(insets.top), bottom: Float(insets.bottom),
                               left: Float(insets.left), right: Float(insets.right))
        }
        window.isHidden = false
        overlay = window
    }

    private func menuItems() -> [UIMenuElement] {
        let keyboard = UIAction(title: "Teclado", image: UIImage(systemName: "keyboard")) { [weak self] _ in
            guard let overlay = self?.overlay else { return }
            overlay.setKeyboard(visible: !overlay.isKeyboardVisible)
        }
        let speed = UIMenu(title: "Velocidad", image: UIImage(systemName: "forward"), children: [1, 2, 3, 4].map { times in
            UIAction(title: times == 1 ? "Normal" : "×\(times)") { [engine] _ in engine.setSpeed(times) }
        })
        guard configuration.settings.rpg["cheats"]?.boolValue == true else { return [keyboard, speed] }
        let cheats = UIAction(title: "Trucos", image: UIImage(systemName: "wand.and.stars")) { [weak self] _ in
            self?.tap(AndroidKey.home)
        }
        return [keyboard, speed, cheats]
    }

    /// Pulsa y suelta una tecla. El juego mira el teclado una vez por fotograma.
    private func tap(_ code: Int) {
        guard let key = AndroidKey(code: code) else { return }
        engine.key(key.sdlScancode, down: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [engine] in engine.key(key.sdlScancode, down: false) }
    }

    /// Con un campo de texto abierto en el juego se envía el texto; si no, las teclas.
    private func type(_ text: String) {
        if text == "\n" {
            tap(AndroidKey.enter)
        } else if engine.isTextInputActive {
            try? engine.set("mkxp_pushTextInput", text)
        } else {
            for character in text { AndroidKey.code(for: character).map(tap) }
        }
    }

    private func quit() {
        timer?.invalidate()
        engine.call("mkxp_requestTerminate")
        // Si el juego no responde, se cierra igualmente.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { NativeEngine.exitApp() }
    }

    // MARK: - Avisos del juego

    private func showError(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rtp = configuration.missingRTP, let folder = RGSSConfiguration.rtpFolders[game.type] {
            text += "\n\nEl juego usa los recursos de RPG Maker («\(rtp)»), que no están en la carpeta JoiPlay/RTP/\(folder) de la app Archivos."
        }
        present(title: "Error del juego", text: text, button: "Cerrar") { [engine] in engine.call("mkxp_signalErrorDismissed") }
    }

    private func showNotice(_ text: String) {
        present(title: game.title, text: text, button: "Aceptar") { [engine] in engine.call("mkxp_signalInfoDismissed") }
    }

    private func present(title: String, text: String, button: String, then done: @escaping () -> Void) {
        stage.dismissSplash(animated: false)
        if overlay == nil, let scene = GameStage.scene { installOverlay(in: scene) }
        guard let overlay else { return done() }
        let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: button, style: .default) { _ in done() })
        overlay.rootViewController?.present(alert, animated: true)
    }
}

/// Ventana por encima de la del juego, con el mando y el menú.
private final class RGSSOverlayWindow: UIWindow {
    var onText: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onSafeArea: ((UIEdgeInsets) -> Void)?

    private let keyboard = KeyboardInputView()
    private weak var gameWindow: UIWindow?

    init(windowScene: UIWindowScene, controls: GameControlsView) {
        super.init(windowScene: windowScene)
        gameWindow = windowScene.keyWindow
        windowLevel = .normal + 1
        backgroundColor = .clear
        rootViewController = OverlayViewController(controls: controls) { [weak self] in self?.onSafeArea?($0) }
        keyboard.onText = { [weak self] in self?.onText?($0) }
        keyboard.onDelete = { [weak self] in self?.onDelete?() }
        rootViewController?.view.addSubview(keyboard)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Lo que no es un control pasa a la ventana del juego.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        return view === self || view === rootViewController?.view ? nil : view
    }

    var isKeyboardVisible: Bool { keyboard.isFirstResponder }

    /// Solo la ventana principal recibe lo que se escribe.
    func setKeyboard(visible: Bool) {
        if visible {
            makeKey()
            keyboard.becomeFirstResponder()
        } else {
            keyboard.resignFirstResponder()
            gameWindow?.makeKey()
        }
    }
}

private final class OverlayViewController: UIViewController {
    private let controls: GameControlsView
    private let onSafeArea: (UIEdgeInsets) -> Void

    init(controls: GameControlsView, onSafeArea: @escaping (UIEdgeInsets) -> Void) {
        self.controls = controls
        self.onSafeArea = onSafeArea
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        controls.frame = view.bounds
        controls.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(controls)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        onSafeArea(view.safeAreaInsets)
    }
}
