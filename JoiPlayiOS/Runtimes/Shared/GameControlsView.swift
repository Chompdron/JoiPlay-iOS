import UIKit

/// Mando en pantalla y botón de menú por encima de un juego. Los demás toques pasan al juego.
final class GameControlsView: UIView {
    /// Se llama al tocar en cualquier sitio, también fuera de los controles.
    var onTouch: (() -> Void)?

    private let game: Game
    private let gamepad: VirtualGamepadView
    private let actions: () -> [UIMenuElement]
    private let onExit: () -> Void

    /// - actions: opciones del menú propias de cada motor. Se piden cada vez que se abre.
    init(game: Game, settings: Settings, onKey: @escaping (Int, Bool) -> Void,
         actions: @escaping () -> [UIMenuElement] = { [] }, onExit: @escaping () -> Void) {
        self.game = game
        self.actions = actions
        self.onExit = onExit
        gamepad = VirtualGamepadView(settings: settings)
        super.init(frame: .zero)
        gamepad.onKey = onKey
        gamepad.isHidden = settings.gamepad["hideGamepad"]?.boolValue == true

        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "ellipsis.circle.fill"), for: .normal)
        button.setPreferredSymbolConfiguration(.init(pointSize: 26), forImageIn: .normal)
        button.accessibilityLabel = "Menú del juego"
        button.tintColor = UIColor(white: 1, alpha: 0.6)
        button.showsMenuAsPrimaryAction = true
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] show in
            show(self?.menuItems() ?? [])
        }])

        for view in [gamepad, button] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            gamepad.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            gamepad.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            gamepad.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            gamepad.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            button.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 4),
            button.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 4),
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        onTouch?()
        let view = super.hitTest(point, with: event)
        return view === self ? nil : view
    }

    private func menuItems() -> [UIMenuElement] {
        let pad = UIAction(
            title: gamepad.isHidden ? "Mostrar el mando" : "Ocultar el mando", image: UIImage(systemName: "gamecontroller")
        ) { [gamepad] _ in gamepad.isHidden.toggle() }
        let exit = UIMenu(title: "Salir del juego", image: UIImage(systemName: "xmark"), options: .destructive, children: [
            UIAction(title: "Salir sin guardar", attributes: .destructive) { [onExit] _ in onExit() },
        ])
        return [pad] + actions() + [exit]
    }
}

/// Escribe con el teclado del sistema en un juego que no tiene campos de texto de iOS.
final class KeyboardInputView: UIView, UIKeyInput {
    var onText: ((String) -> Void)?
    var onDelete: (() -> Void)?

    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType = .no
    var keyboardAppearance: UIKeyboardAppearance = .dark

    var hasText: Bool { true }
    override var canBecomeFirstResponder: Bool { true }

    func insertText(_ text: String) { onText?(text) }
    func deleteBackward() { onDelete?() }

    /// Opción del menú que lo enseña o lo esconde.
    static func menuItem(_ toggle: @escaping () -> Void) -> UIAction {
        UIAction(title: "Teclado", image: UIImage(systemName: "keyboard")) { _ in toggle() }
    }
}
