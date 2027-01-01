import CRenPlayBridge
import UIKit

/// Giro de la pantalla durante un juego.
enum GameOrientation: String, CaseIterable, Identifiable {
    case landscape, portrait, any

    var id: String { rawValue }

    var title: String {
        switch self {
        case .landscape: return "Horizontal"
        case .portrait: return "Vertical"
        case .any: return "Libre"
        }
    }

    /// Modo de `renplay_set_preferred_orientation`.
    var bridgeMode: Int32 {
        switch self {
        case .any: return 0
        case .portrait: return 3
        case .landscape: return 4
        }
    }
}

/// Prepara la pantalla para un motor nativo: la gira, la tapa mientras carga y aparta las ventanas de
/// la app.
@MainActor
final class GameStage {
    private var splash: LaunchSplashWindow?
    private var hidden: [(window: UIWindow, controller: UIViewController?)] = []

    static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    /// Gira la pantalla y espera a que termine: si el motor arranca a medio giro, el juego cambia de
    /// tamaño mientras carga.
    static func rotate(to orientation: GameOrientation) async {
        renplay_set_preferred_orientation(orientation.bridgeMode)
        guard orientation != .any, let scene else { return }
        func isReady() -> Bool {
            let size = scene.effectiveGeometry.coordinateSpace.bounds.size
            return (size.width > size.height) == (orientation == .landscape)
        }
        guard !isReady() else { return }
        // En un iPad con ventanas la app no puede girar: no hay que esperar para siempre.
        for _ in 0..<30 where !isReady() { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// Para los motores que no sueltan el hilo principal hasta el final del juego. Con un Timer y no
    /// con GCD: mientras tanto siguen atendiendo el run loop, y así la cola principal (teclado, UIKit)
    /// también avanza.
    static func runOnMainLoop<T>(_ work: @escaping @MainActor () -> T) async -> T {
        await withCheckedContinuation { continuation in
            let timer = Timer(timeInterval: 0.18, repeats: false) { _ in
                MainActor.assumeIsolated { continuation.resume(returning: work()) }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func showSplash(for game: Game, status: String) {
        guard let scene = Self.scene else { return }
        let window = LaunchSplashWindow(
            windowScene: scene, title: game.title, status: status,
            artwork: game.iconURL.flatMap { UIImage(contentsOfFile: $0.path) })
        window.isHidden = false
        splash = window
    }

    func dismissSplash(animated: Bool) {
        guard let window = splash else { return }
        splash = nil
        UIView.animate(withDuration: animated ? 0.28 : 0) {
            window.alpha = 0
        } completion: { _ in
            window.isHidden = true
            window.rootViewController = nil
        }
    }

    func hideAppWindows() {
        hidden = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter { $0 !== splash }
            .map { window in
                let controller = window.rootViewController
                window.rootViewController = nil
                window.isHidden = true
                return (window, controller)
            }
    }

    /// Deja la app como estaba, si el motor no ha podido arrancar.
    func restoreApp() {
        dismissSplash(animated: false)
        renplay_set_preferred_orientation(0)
        for (window, controller) in hidden {
            window.rootViewController = controller
            window.isHidden = false
            window.makeKeyAndVisible()
        }
        hidden = []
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
