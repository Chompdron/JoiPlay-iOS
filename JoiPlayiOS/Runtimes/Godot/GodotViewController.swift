import Darwin
import UIKit

/// Enseña un juego de Godot con el mando y el menú de JoiPlay encima. El motor dibuja con el ciclo
/// normal de la app, pero no se puede descargar: la app se cierra al salir del juego.
final class GodotViewController: UIViewController, GameScreen {
    /// El motor avisa con una función de C, que no puede guardar a quién avisa.
    private static weak var current: GodotViewController?

    var onExit: (() -> Void)?

    private let request: RuntimeLaunchRequest
    private let library: GodotLibrary
    private let game: UIViewController
    private let inactivity: InactivityMonitor
    private var inactivityTimer: Timer?

    init(request: RuntimeLaunchRequest, library: GodotLibrary, game: UIViewController) {
        self.request = request
        self.library = library
        self.game = game
        inactivity = InactivityMonitor(minutes: request.settings.screenTimeout)
        super.init(nibName: nil, bundle: nil)
        Self.current = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var prefersStatusBarHidden: Bool { true }
    override var childForHomeIndicatorAutoHidden: UIViewController? { game }
    override var childForScreenEdgesDeferringSystemGestures: UIViewController? { game }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let controls = GameControlsView(game: request.game, settings: request.settings, onKey: { [library] code, down in
            if let key = GodotKey(androidCode: code) { library.key(key, down: down) }
        }, onExit: { [weak self] in self?.quit() })
        controls.onTouch = { [inactivity] in inactivity.touch() }

        addChild(game)
        for view in [game.view!, controls] {
            view.frame = self.view.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            self.view.addSubview(view)
        }
        game.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        library.setActive(true)
        observe(UIScene.didActivateNotification) { $0.setActive(true) }
        observe(UIScene.willDeactivateNotification) { $0.setActive(false) }
        observe(UIScene.didEnterBackgroundNotification) { $0.setBackground(true) }
        observe(UIScene.willEnterForegroundNotification) { $0.setBackground(false) }
        inactivityTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self, self.inactivity.expires() { self.quit() }
            }
        }
    }

    private func observe(_ name: Notification.Name, _ notify: @escaping @MainActor (GodotLibrary) -> Void) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [library] _ in
            MainActor.assumeIsolated { notify(library) }
        }
    }

    /// El juego ha pedido cerrarse.
    static func gameDidQuit() {
        current?.quit()
    }

    private func quit() {
        // Si el motor se queda parado al cerrar el juego, la app termina igualmente.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { Darwin._exit(0) }
        RunningGame.end()
        library.finish()
        NativeEngine.exitApp()
    }
}
