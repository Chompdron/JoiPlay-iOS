import UIKit

/// Mando en pantalla (`VirtualGamepadView.kt`): cruceta y botones X, Y, Z, A, B, C, L y R. Las
/// teclas, la opacidad y el tamaño salen del mapa `gamepad` de los ajustes. Los toques fuera de
/// los botones pasan al juego.
final class VirtualGamepadView: UIView {
    /// Código de tecla de Android, y si se pulsa o se suelta.
    var onKey: ((Int, Bool) -> Void)?

    private struct Button {
        let label: String
        let code: Int
        var frame = CGRect.zero
    }

    private struct TrackedTouch {
        let onDPad: Bool
        var codes: Set<Int>
    }

    private var buttons: [Button]
    private let scale: CGFloat
    private let diagonal: Bool
    private let haptics: UIImpactFeedbackGenerator?
    private var dpadCenter = CGPoint.zero
    private var dpadRadius: CGFloat { 74 * scale }
    private var touches: [ObjectIdentifier: TrackedTouch] = [:]
    private var pressed: Set<Int> = []

    init(settings: Settings) {
        let pad = settings.gamepad
        func value(_ key: String, _ fallback: Int) -> Int { pad[key]?.intValue ?? fallback }
        buttons = [
            Button(label: "X", code: value("xKeyCode", 54)),
            Button(label: "Y", code: value("yKeyCode", 113)),
            Button(label: "Z", code: value("zKeyCode", 45)),
            Button(label: "A", code: value("aKeyCode", 52)),
            Button(label: "B", code: value("bKeyCode", 59)),
            Button(label: "C", code: value("cKeyCode", 46)),
            Button(label: "L", code: value("lKeyCode", 66)),
            Button(label: "R", code: value("rKeyCode", 111)),
        ]
        scale = CGFloat(min(max(value("btnScale", 100), 50), 200)) / 100
        diagonal = pad["diagonalMovement"]?.boolValue ?? true
        haptics = pad["hapticFeedback"]?.boolValue == true ? UIImpactFeedbackGenerator(style: .light) : nil
        super.init(frame: .zero)
        alpha = CGFloat(min(max(value("btnOpacity", 50), 10), 100)) / 100
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHidden: Bool {
        didSet { if isHidden { releaseAll() } }
    }

    // MARK: - Disposición

    override func layoutSubviews() {
        super.layoutSubviews()
        let margin: CGFloat = 16
        let size = 54 * scale
        let gap = 10 * scale
        dpadCenter = CGPoint(x: margin + dpadRadius, y: bounds.height - margin - dpadRadius)
        for index in 0..<6 {
            let column = CGFloat(2 - index % 3)
            let row: CGFloat = index < 3 ? 1 : 0
            buttons[index].frame = CGRect(
                x: bounds.width - margin - size - column * (size + gap),
                y: bounds.height - margin - size - row * (size + gap),
                width: size, height: size
            )
        }
        let shoulder = CGSize(width: size * 1.3, height: size * 0.66)
        buttons[6].frame = CGRect(
            origin: CGPoint(x: margin, y: dpadCenter.y - dpadRadius - gap - shoulder.height), size: shoulder)
        buttons[7].frame = CGRect(
            origin: CGPoint(x: bounds.width - margin - shoulder.width, y: buttons[0].frame.minY - gap - shoulder.height),
            size: shoulder)
        // VoiceOver no ve los botones, porque están dibujados en la misma vista.
        accessibilityElements = buttons.map { button in
            let element = UIAccessibilityElement(accessibilityContainer: self)
            element.accessibilityLabel = "Botón \(button.label)"
            element.accessibilityTraits = .button
            element.accessibilityFrameInContainerSpace = button.frame
            return element
        }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let idle = UIColor(white: 0.1, alpha: 0.75)
        let active = UIColor.systemBlue
        context.setLineWidth(1.5)
        context.setStrokeColor(UIColor(white: 1, alpha: 0.7).cgColor)

        let pad = CGRect(x: dpadCenter.x - dpadRadius, y: dpadCenter.y - dpadRadius,
                         width: dpadRadius * 2, height: dpadRadius * 2)
        context.setFillColor(idle.cgColor)
        context.fillEllipse(in: pad)
        context.strokeEllipse(in: pad)
        let arrows: [(String, Int, CGFloat, CGFloat)] = [
            ("▲", AndroidKey.up, 0, -0.62), ("▼", AndroidKey.down, 0, 0.62),
            ("◀", AndroidKey.left, -0.62, 0), ("▶", AndroidKey.right, 0.62, 0),
        ]
        for (symbol, code, dx, dy) in arrows {
            let center = CGPoint(x: dpadCenter.x + dpadRadius * dx, y: dpadCenter.y + dpadRadius * dy)
            draw(symbol, at: center, size: 22 * scale, color: pressed.contains(code) ? active : .white)
        }

        for button in buttons {
            context.setFillColor((pressed.contains(button.code) ? active : idle).cgColor)
            let path = UIBezierPath(roundedRect: button.frame, cornerRadius: button.frame.height / 2)
            context.addPath(path.cgPath)
            context.drawPath(using: .fillStroke)
            draw(button.label, at: CGPoint(x: button.frame.midX, y: button.frame.midY),
                 size: button.frame.height * 0.42, color: .white)
        }
    }

    private func draw(_ text: String, at center: CGPoint, size: CGFloat, color: UIColor) {
        let string = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
        ])
        let bounds = string.size()
        string.draw(at: CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2))
    }

    // MARK: - Toques

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        isOnDPad(point) || !codes(at: point, onDPad: false).isEmpty
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { track(touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { track(touches) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { forget(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { forget(touches) }

    private func track(_ changed: Set<UITouch>) {
        for touch in changed {
            let point = touch.location(in: self)
            // Un dedo que empieza en la cruceta la sigue moviendo aunque se salga de ella.
            let onDPad = touches[ObjectIdentifier(touch)]?.onDPad ?? isOnDPad(point)
            touches[ObjectIdentifier(touch)] = TrackedTouch(onDPad: onDPad, codes: codes(at: point, onDPad: onDPad))
        }
        sendChanges()
    }

    private func forget(_ ended: Set<UITouch>) {
        for touch in ended { touches[ObjectIdentifier(touch)] = nil }
        sendChanges()
    }

    private func releaseAll() {
        touches.removeAll()
        sendChanges()
    }

    private func sendChanges() {
        let current = touches.values.reduce(into: Set<Int>()) { $0.formUnion($1.codes) }
        guard current != pressed else { return }
        let released = pressed.subtracting(current)
        let added = current.subtracting(pressed)
        pressed = current
        released.forEach { onKey?($0, false) }
        added.forEach { onKey?($0, true) }
        if !added.isEmpty { haptics?.impactOccurred() }
        setNeedsDisplay()
    }

    private func isOnDPad(_ point: CGPoint) -> Bool {
        hypot(point.x - dpadCenter.x, point.y - dpadCenter.y) <= dpadRadius * 1.15
    }

    func codes(at point: CGPoint, onDPad: Bool) -> Set<Int> {
        guard onDPad else {
            return Set(buttons.filter { $0.frame.insetBy(dx: -4, dy: -4).contains(point) }.map(\.code))
        }
        let dx = point.x - dpadCenter.x
        let dy = point.y - dpadCenter.y
        guard hypot(dx, dy) > dpadRadius * 0.2 else { return [] }
        let horizontal = dx < 0 ? AndroidKey.left : AndroidKey.right
        let vertical = dy < 0 ? AndroidKey.up : AndroidKey.down
        // En diagonal (a más de 22,5° de los ejes) se pulsan las dos direcciones.
        if diagonal, min(abs(dx), abs(dy)) > max(abs(dx), abs(dy)) * 0.414 { return [horizontal, vertical] }
        return abs(dx) > abs(dy) ? [horizontal] : [vertical]
    }
}
