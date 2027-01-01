// SPDX-FileCopyrightText: 2026 RenPlay Contributors
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Adaptado de EngineLauncher.swift de RenPlay: mismas fases de arranque, con los ajustes, las
// carpetas y los parches de JoiPlay.

import CRenPlayBridge
import Darwin
import RenPlayCore
import UIKit

enum RenPyLaunchError: LocalizedError {
    case noEngine
    case notAGame(String)
    case missingResource(String)
    case alreadyRan
    case engine(String)

    var errorDescription: String? {
        switch self {
        case .noEngine:
            return "Esta compilación de JoiPlay no incluye ningún motor de Ren'Py."
        case .notAGame(let title):
            return "La carpeta de «\(title)» no existe o no contiene un juego de Ren'Py."
        case .missingResource(let name):
            return "Falta un archivo de la app: \(name). Vuelve a instalar JoiPlay."
        case .alreadyRan:
            return "Ya se ha usado un motor de Ren'Py desde que abriste JoiPlay. Cierra la app del todo y ábrela de nuevo para jugar."
        case .engine(let detail):
            return detail
        }
    }
}

struct RenPyLaunch {
    var game: Game
    var engine: EngineInfo
    var settings: Settings
    var saveSlot: String?
    var tool: RenPyTool?
}

/// Arranca un motor de Ren'Py dentro del proceso de la app. El motor ocupa el hilo principal hasta
/// que se sale del juego y no se puede descargar: entonces la app termina, y cada sesión admite un
/// solo motor.
@MainActor
final class RenPyLauncher {
    private let catalog: RenPyEngineCatalog
    private var overlayWindow: GameOverlayWindow?
    private var splashWindow: LaunchSplashWindow?
    private var overlayTimer: Timer?
    private var gameWindowSeenAt: CFTimeInterval?

    init(catalog: RenPyEngineCatalog) {
        self.catalog = catalog
    }

    /// No devuelve nunca: o el proceso termina al salir del juego, o lanza un error.
    func launch(_ launch: RenPyLaunch, status: @escaping (String) -> Void) async throws -> Never {
        let game = launch.game
        guard LibraryStore.isValidRenPyGame(at: game.folderURL) else {
            throw RenPyLaunchError.notAGame(game.title)
        }
        let framework = catalog.frameworkURL(for: launch.engine)
        let engineRoot = try await unpackEngine(launch.engine, status: status)
        try Self.syncScripts(into: engineRoot)

        RenPyTool.removeHelpers(from: game)
        try prepareFolders(for: game)
        if let tool = launch.tool {
            try tool.install(in: game, engine: launch.engine)
        } else {
            status("Guardando una copia de las partidas…")
            await Self.backUpSaves(of: game)
        }
        status("Abriendo \(game.title)…")

        renplay_capture_window_scene()
        showSplash(for: launch)
        await rotate(to: RenPyOrientation(settings: launch.settings))
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Never, Error>) in
            // Con un Timer y no con GCD: mientras el motor bloquea este hilo, SDL sigue atendiendo
            // el run loop, y así la cola principal (teclado, UIKit) también avanza.
            let timer = Timer(timeInterval: 0.18, repeats: false) { [self] _ in
                MainActor.assumeIsolated {
                    continuation.resume(throwing: run(launch, framework: framework, engineRoot: engineRoot))
                }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    // MARK: - Preparación

    private func unpackEngine(_ engine: EngineInfo, status: (String) -> Void) async throws -> URL {
        let root = Paths.engines.appendingPathComponent(engine.version, isDirectory: true)
        let marker = root.appendingPathComponent(".ready_\(engine.engineSha256 ?? engine.releaseTag)")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return root }

        status("Preparando Ren'Py \(engine.version) por primera vez…")
        let archive = catalog.archiveURL(for: engine)
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            try? fm.removeItem(at: root)
            try ArchiveExtractor.extractZip(at: archive, to: root)
            try Data().write(to: marker, options: .atomic)
        }.value
        return root
    }

    /// Los scripts de JoiPlay van con la app y no con los motores: se copian en cada arranque para
    /// que una actualización los cambie también en los motores ya descomprimidos.
    private static func syncScripts(into engineRoot: URL) throws {
        let fm = FileManager.default
        func copy(_ name: String, to target: URL) throws {
            guard let data = try? Data(contentsOf: RenPyTool.resource(name)) else {
                throw RenPyLaunchError.missingResource(name)
            }
            for suffix in ["c", "b"] {
                try? fm.removeItem(at: target.deletingLastPathComponent()
                    .appendingPathComponent(target.lastPathComponent + suffix))
            }
            try data.write(to: target, options: .atomic)
        }
        let base = engineRoot.appendingPathComponent("base", isDirectory: true)
        try? fm.removeItem(at: base.appendingPathComponent("__pycache__"))
        try copy("engine_main.py", to: base.appendingPathComponent("main.py"))
        for script in ["99renplay_overrides.rpy", "99joiplay_settings.rpy"] {
            try copy(script, to: base.appendingPathComponent("renpy/common/\(script)"))
        }
    }

    private func prepareFolders(for game: Game) throws {
        let fm = FileManager.default
        for folder in [game.savesURL, game.logsURL, Paths.multipersistent] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        // Restos de una recarga de scripts interrumpida: harían que el juego empezara a medias.
        for name in (try? fm.contentsOfDirectory(atPath: game.savesURL.path)) ?? []
        where name.hasPrefix("_reload-") && name.hasSuffix(".save") {
            try? fm.removeItem(at: game.savesURL.appendingPathComponent(name))
        }
    }

    private static func backUpSaves(of game: Game) async {
        let saves = game.savesURL
        let backups = Paths.backups.appendingPathComponent(game.id, isDirectory: true)
        await Task.detached(priority: .userInitiated) {
            _ = try? SaveManager().createBackup(of: saves, to: backups, maxBackups: 3, skipIfUnchanged: true)
        }.value
    }

    // MARK: - Motor

    /// Ejecuta el motor en el hilo principal. Solo vuelve si no ha podido arrancar.
    private func run(_ launch: RenPyLaunch, framework: URL, engineRoot: URL) -> Error {
        let game = launch.game
        let settings = launch.settings
        let hud = HUDPreferences.load()
        let safeMode = RenPyOption.safeMode.isOn(in: settings)
        func flag(_ option: RenPyOption) -> Int32 { option.isOn(in: settings) ? 1 : 0 }

        // Como en Android: los parches del usuario en la carpeta JoiPlay sustituyen a los de la app.
        let userPatches = FileManager.default.fileExists(atPath: Paths.userPatches.path)
        let patches = userPatches ? Paths.userPatches : RenPyTool.resource("patches.json")
        for (name, value) in RenPyEnvironment.variables(for: settings, patches: patches) {
            if let value { setenv(name, value, 1) } else { unsetenv(name) }
        }
        launch.tool?.setEnvironment()

        renplay_clear_smb_mount()
        if safeMode { renplay_configure_gestures(0, 0, 0, 0, 0, 0, 0) } else { hud.gestures.apply() }

        renplay_capture_window_scene()
        let hidden = hideAppWindows()
        installOverlayWhenReady(launch, hud: hud)

        let variant = RenPyEnvironment.variant(for: settings)
        let screenshots = Paths.screenshots.appendingPathComponent(game.id, isDirectory: true)
        if hud.screenshotMode != 1 {
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        }
        if launch.tool == nil { RunningGame.begin(game.title) }
        var message = [CChar](repeating: 0, count: 1024)
        let code = renplay_launch_engine(
            framework.path,
            engineRoot.path,
            game.folder,
            game.savesURL.path,
            game.logsURL.path,
            Paths.multipersistent.path,
            variant,
            launch.saveSlot ?? "",
            screenshots.path,
            Int32(hud.screenshotMode),
            launch.engine.sdlVersion.contains("3") ? 3 : 2,
            flag(.network),
            0, // config.developer: los trucos funcionan sin él.
            safeMode ? 0 : flag(.cheats),
            safeMode ? 0 : flag(.forceRollback),
            safeMode ? 0 : flag(.forceSkip),
            safeMode ? 0 : flag(.skipUnseen),
            safeMode ? 1 : flag(.lessMemory),
            flag(.lessUpdates),
            safeMode ? 0 : flag(.transparentTextbox),
            safeMode ? 0 : 1,
            safeMode ? 1 : 0,
            hud.volume,
            &message,
            message.count
        )
        RunningGame.end()
        if code == 0 {
            // Python y SDL no se pueden volver a iniciar en el mismo proceso.
            fflush(nil)
            Darwin._exit(0)
        }

        removeOverlay()
        dismissSplash(animated: false)
        renplay_set_preferred_orientation(0)
        for (window, controller) in hidden {
            window.rootViewController = controller
            window.isHidden = false
            window.makeKeyAndVisible()
        }
        if code == -4 { return RenPyLaunchError.alreadyRan }
        let detail = String(cString: message)
        return RenPyLaunchError.engine(
            detail.isEmpty ? "El motor se ha cerrado con el código \(code). Mira el registro del juego." : detail)
    }

    /// Gira la pantalla y espera a que termine: si el motor arranca a medio giro, el juego cambia de
    /// tamaño mientras carga.
    private func rotate(to orientation: RenPyOrientation) async {
        renplay_set_preferred_orientation(orientation.bridgeMode)
        guard orientation != .any, let scene = activeScene else { return }
        func isReady() -> Bool {
            let size = scene.effectiveGeometry.coordinateSpace.bounds.size
            return (size.width > size.height) == (orientation == .landscape)
        }
        guard !isReady() else { return }
        // En un iPad con ventanas la app no puede girar: no hay que esperar para siempre.
        for _ in 0..<30 where !isReady() { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(400))
    }

    private func hideAppWindows() -> [(UIWindow, UIViewController?)] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter { $0 !== overlayWindow && $0 !== splashWindow }
            .map { window in
                let controller = window.rootViewController
                window.rootViewController = nil
                window.isHidden = true
                return (window, controller)
            }
    }

    // MARK: - Panel y pantalla de carga

    private var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private func installOverlayWhenReady(_ launch: RenPyLaunch, hud: HUDPreferences) {
        gameWindowSeenAt = nil
        let timer = Timer(timeInterval: 0.2, repeats: true) { [self] _ in
            MainActor.assumeIsolated {
                guard renplay_has_sdl_window() != 0 else { return }
                let seen = gameWindowSeenAt ?? CACurrentMediaTime()
                gameWindowSeenAt = seen
                // Si el juego no avisa de que está listo, a los 3,5 s se enseña igualmente.
                guard renplay_is_engine_ready() != 0 || CACurrentMediaTime() - seen >= 3.5 else { return }
                overlayTimer?.invalidate()
                overlayTimer = nil
                installOverlay(launch, hud: hud)
                dismissSplash(animated: true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        overlayTimer = timer
    }

    private func installOverlay(_ launch: RenPyLaunch, hud: HUDPreferences) {
        guard let scene = activeScene else { return }
        let settings = launch.settings
        let safeMode = RenPyOption.safeMode.isOn(in: settings)
        let gamepad = VirtualGamepadView(settings: settings)
        gamepad.isHidden = !RenPyOption.gamepad.isOn(in: settings)
        let window = GameOverlayWindow(
            windowScene: scene,
            gameID: launch.game.id,
            gameName: launch.game.title,
            logDir: launch.game.logsURL,
            opacity: hud.opacity,
            initialVolume: hud.volume,
            showFloatingButton: true,
            showFPS: hud.showFPS,
            showQuickBar: hud.showQuickBar,
            mouseSpeed: hud.mouseSpeed,
            initialTransparentTextboxes: !safeMode && RenPyOption.transparentTextbox.isOn(in: settings),
            initialVariants: RenPyEnvironment.variant(for: settings).split(separator: " ").map(String.init),
            screenshotDestMode: hud.screenshotMode,
            initialGestures: hud.gestures,
            isSafeMode: safeMode,
            cheats: RenPyOption.cheats.isOn(in: settings),
            gamepad: gamepad,
            inactivity: InactivityMonitor(minutes: settings.screenTimeout),
            onPersistSettings: { opacity, showFPS, showQuickBar, mouseSpeed, screenshotMode, volume in
                HUDPreferences.update {
                    $0.opacity = opacity
                    $0.showFPS = showFPS
                    $0.showQuickBar = showQuickBar
                    $0.mouseSpeed = mouseSpeed
                    $0.screenshotMode = screenshotMode
                    $0.volume = volume
                }
            },
            onPersistGestures: { gestures in
                if !safeMode { gestures.apply() }
                HUDPreferences.update { $0.gestures = gestures }
            }
        )
        window.isHidden = false
        overlayWindow = window
    }

    private func removeOverlay() {
        overlayTimer?.invalidate()
        overlayTimer = nil
        overlayWindow?.isHidden = true
        overlayWindow?.rootViewController = nil
        overlayWindow = nil
    }

    private func showSplash(for launch: RenPyLaunch) {
        guard let scene = activeScene else { return }
        let window = LaunchSplashWindow(
            windowScene: scene,
            title: launch.game.title,
            status: launch.tool?.progressText ?? "Ren'Py \(launch.engine.version)",
            artwork: launch.game.iconURL.flatMap { UIImage(contentsOfFile: $0.path) }
        )
        window.isHidden = false
        splashWindow = window
    }

    private func dismissSplash(animated: Bool) {
        guard let window = splashWindow else { return }
        splashWindow = nil
        UIView.animate(withDuration: animated ? 0.28 : 0) {
            window.alpha = 0
        } completion: { _ in
            window.isHidden = true
            window.rootViewController = nil
        }
    }
}

/// Tapa la pantalla mientras el motor carga con el hilo principal bloqueado. La barra se mueve con
/// Core Animation, que no depende de ese hilo.
private final class LaunchSplashWindow: UIWindow {
    init(windowScene: UIWindowScene, title: String, status: String, artwork: UIImage?) {
        super.init(windowScene: windowScene)
        windowLevel = .statusBar + 5
        isUserInteractionEnabled = false
        rootViewController = LaunchSplashViewController(title: title, status: status, artwork: artwork)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var canBecomeKey: Bool { false }
}

private final class LaunchSplashViewController: UIViewController {
    private let status: String
    private let artwork: UIImage?
    private let indicator = CALayer()

    init(title: String, status: String, artwork: UIImage?) {
        self.status = status
        self.artwork = artwork
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.06, green: 0.07, blue: 0.10, alpha: 1)

        let image = UIImageView(image: artwork ?? UIImage(systemName: "gamecontroller.fill"))
        image.tintColor = .white
        image.contentMode = artwork == nil ? .scaleAspectFit : .scaleAspectFill
        image.clipsToBounds = true
        image.layer.cornerRadius = 24

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.textColor = .white
        titleLabel.font = .preferredFont(forTextStyle: .title3)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2

        let statusLabel = UILabel()
        statusLabel.text = status
        statusLabel.textColor = UIColor(white: 1, alpha: 0.65)
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        let bar = UIView()
        bar.backgroundColor = UIColor(white: 1, alpha: 0.14)
        bar.layer.cornerRadius = 2
        bar.layer.masksToBounds = true
        indicator.frame = CGRect(x: 0, y: 0, width: 76, height: 4)
        indicator.cornerRadius = 2
        indicator.backgroundColor = UIColor.systemBlue.cgColor
        bar.layer.addSublayer(indicator)

        let stack = UIStackView(arrangedSubviews: [image, titleLabel, statusLabel, bar])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            image.widthAnchor.constraint(equalToConstant: 112),
            image.heightAnchor.constraint(equalToConstant: 112),
            bar.widthAnchor.constraint(equalToConstant: 200),
            bar.heightAnchor.constraint(equalToConstant: 4),
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 32),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let slide = CABasicAnimation(keyPath: "position.x")
        slide.fromValue = 38
        slide.toValue = 162
        slide.duration = 0.95
        slide.autoreverses = true
        slide.repeatCount = .infinity
        slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        slide.isRemovedOnCompletion = false
        indicator.add(slide, forKey: "slide")
    }
}
