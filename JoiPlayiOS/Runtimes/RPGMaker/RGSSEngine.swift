import Foundation

/// Funciones de mkxp-z que usa JoiPlay (`app_bridge.h`). El motor llama a casi todos los avisos
/// desde sus propios hilos.
@MainActor
struct RGSSEngine {
    typealias Notice = @Sendable @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias TextNotice = @Sendable @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    typealias ModeNotice = @Sendable @convention(c) (Int32, UnsafeMutableRawPointer?) -> Void

    private typealias Action = @convention(c) () -> Void
    private typealias SetText = @convention(c) (UnsafePointer<CChar>) -> Void
    private typealias SetTexts = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> Void
    private typealias SetFlag = @convention(c) (Bool) -> Void
    private typealias SetNumber = @convention(c) (Int32) -> Void

    private let library: NativeEngine

    init() throws {
        library = try NativeEngine.open("RGSS", engine: "RPG Maker")
    }

    func set(_ function: String, _ text: String) throws {
        try library.function(function, as: SetText.self)(text)
    }

    func set(_ function: String, _ first: String, _ second: String) throws {
        try library.function(function, as: SetTexts.self)(first, second)
    }

    func set(_ function: String, _ flag: Bool) throws {
        try library.function(function, as: SetFlag.self)(flag)
    }

    func call(_ function: String) {
        try? library.function(function, as: Action.self)()
    }

    func onNotice(_ function: String, _ notice: @escaping Notice) throws {
        typealias Register = @convention(c) (Notice, UnsafeMutableRawPointer?) -> Void
        try library.function(function, as: Register.self)(notice, nil)
    }

    func onText(_ function: String, _ notice: @escaping TextNotice) throws {
        typealias Register = @convention(c) (TextNotice, UnsafeMutableRawPointer?) -> Void
        try library.function(function, as: Register.self)(notice, nil)
    }

    func onMode(_ function: String, _ notice: @escaping ModeNotice) throws {
        typealias Register = @convention(c) (ModeNotice, UnsafeMutableRawPointer?) -> Void
        try library.function(function, as: Register.self)(notice, nil)
    }

    /// - scancode: código de tecla de SDL.
    func key(_ scancode: Int32, down: Bool) {
        typealias Inject = @convention(c) (Int32, Int32) -> Void
        try? library.function("mkxp_injectKeyEvent", as: Inject.self)(scancode, down ? 1 : 0)
    }

    var isTextInputActive: Bool {
        typealias Ask = @convention(c) () -> Int32
        return (try? library.function("mkxp_isTextInputActive", as: Ask.self)()) ?? 0 != 0
    }

    /// Velocidad del juego, de 1 a 9.
    func setSpeed(_ speed: Int) {
        try? library.function("mkxp_setFastForwardMultiplier", as: SetNumber.self)(Int32(speed))
    }

    /// Bordes que tapan la muesca y las esquinas, en puntos.
    func setSafeArea(top: Float, bottom: Float, left: Float, right: Float) {
        typealias SetInsets = @convention(c) (Float, Float, Float, Float) -> Void
        try? library.function("mkxp_setSafeAreaInsets", as: SetInsets.self)(top, bottom, left, right)
    }

    /// Dónde se dibuja el juego con la pantalla en vertical: arriba, para dejar sitio al mando.
    func placeAtTop() throws {
        typealias Apply = @convention(c) (Int32, Bool) -> Void
        try library.function("mkxp_applyPerGameSettings", as: Apply.self)(1, true)
    }

    /// Ocupa el hilo principal hasta que termina el juego.
    func run(_ arguments: [String]) throws -> Int32 {
        typealias Run = @convention(c) (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32
        let run = try library.function("mkxp_run_app", as: Run.self)
        var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        return run(Int32(arguments.count), &argv)
    }
}
