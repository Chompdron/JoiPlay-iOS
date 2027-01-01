import Foundation

/// Interruptor del mapa `renpy` de los ajustes.
struct RenPyOption: Identifiable, Hashable {
    let key: String
    let defaultValue: Bool
    let title: String
    let detail: String

    var id: String { key }

    func isOn(in settings: Settings) -> Bool {
        settings.renpy[key]?.boolValue ?? defaultValue
    }

    // Los mismos que en Android. Falta `renpy_hw_video`, que en iOS no cambia nada.
    static let cheats = RenPyOption(
        key: "cheats", defaultValue: true, title: "Trucos",
        detail: "Añade el menú de desarrollador y la consola al panel del juego.")
    static let autosave = RenPyOption(
        key: "renpy_autosave", defaultValue: false, title: "Autoguardado",
        detail: "Guarda la partida en cada decisión.")
    static let smallVariant = RenPyOption(
        key: "renpy_phonesmallvariant", defaultValue: false, title: "Interfaz de móvil",
        detail: "El juego usa su interfaz para pantallas pequeñas, con textos y botones más grandes.")
    static let vsync = RenPyOption(
        key: "renpy_vsync", defaultValue: true, title: "Sincronización vertical",
        detail: "Evita cortes en la imagen.")
    static let lessMemory = RenPyOption(
        key: "renpy_less_memory", defaultValue: false, title: "Usar menos memoria",
        detail: "Para juegos que se cierran solos. Las imágenes pueden tardar más en aparecer.")
    static let lessUpdates = RenPyOption(
        key: "renpy_less_updates", defaultValue: false, title: "Redibujar menos",
        detail: "Ahorra batería, pero las animaciones van menos fluidas.")
    static let disableGL2 = RenPyOption(
        key: "renpy_dont_use_gl2", defaultValue: false, title: "Renderizador antiguo",
        detail: "Para juegos con fallos gráficos. Solo funciona hasta Ren'Py 8.3.")
    static let recompile = RenPyOption(
        key: "renpy_recompile", defaultValue: false, title: "Recompilar los scripts",
        detail: "Vuelve a compilar el juego en cada inicio. Útil tras modificarlo; arranca más lento.")

    // Solo en iOS.
    static let network = RenPyOption(
        key: "renpy_network", defaultValue: false, title: "Permitir conexión a internet",
        detail: "Si está desactivado, el juego no puede enviar ni descargar nada.")
    static let forceRollback = RenPyOption(
        key: "renpy_force_rollback", defaultValue: false, title: "Permitir siempre retroceder",
        detail: "Aunque el juego lo tenga desactivado.")
    static let forceSkip = RenPyOption(
        key: "renpy_force_skip", defaultValue: false, title: "Permitir siempre saltar texto",
        detail: "Aunque el juego lo tenga desactivado.")
    static let skipUnseen = RenPyOption(
        key: "renpy_skip_unseen", defaultValue: false, title: "Saltar también texto no leído",
        detail: "")
    static let transparentTextbox = RenPyOption(
        key: "renpy_transparent_textbox", defaultValue: false, title: "Cuadro de texto transparente",
        detail: "")
    static let gamepad = RenPyOption(
        key: "renpy_show_gamepad", defaultValue: false, title: "Mostrar el mando al empezar",
        detail: "También se puede mostrar desde el panel del juego.")
    static let safeMode = RenPyOption(
        key: "renpy_safe_mode", defaultValue: false, title: "Modo seguro",
        detail: "Arranca sin trucos, parches ni gestos. Pruébalo si el juego falla.")

    static let android: [RenPyOption] = [
        .cheats, .autosave, .smallVariant, .vsync, .lessMemory, .lessUpdates, .disableGL2, .recompile,
    ]
    static let iOS: [RenPyOption] = [
        .network, .forceRollback, .forceSkip, .skipUnseen, .transparentTextbox, .gamepad, .safeMode,
    ]
}

/// Giro de la pantalla. En Android los juegos de Ren'Py siempre van en horizontal.
enum RenPyOrientation: String, CaseIterable, Identifiable {
    case landscape, portrait, any

    static let key = "renpy_orientation"

    var id: String { rawValue }

    init(settings: Settings) {
        self = settings.renpy[Self.key].flatMap { RenPyOrientation(rawValue: $0.stringValue) } ?? .landscape
    }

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

enum RenPyEnvironment {
    /// Versión del motor elegida a mano en los ajustes del juego.
    static let engineKey = "renpy_engine"

    static func variant(for settings: Settings) -> String {
        RenPyOption.smallVariant.isOn(in: settings) ? "small phone touch" : "medium tablet touch"
    }

    /// Variables de entorno que el puente nativo no pone por su cuenta; `nil` la quita. Las leen el
    /// motor, `engine_main.py` y `99joiplay_settings.rpy`.
    static func variables(for settings: Settings, patches: URL?) -> [String: String?] {
        let safeMode = RenPyOption.safeMode.isOn(in: settings)
        let oldRenderer = RenPyOption.disableGL2.isOn(in: settings)
        return [
            "JOIPLAY_AUTOSAVE": RenPyOption.autosave.isOn(in: settings) ? "1" : "0",
            "JOIPLAY_CHEATS": RenPyOption.cheats.isOn(in: settings) && !safeMode ? "1" : "0",
            "RENPY_GL_VSYNC": RenPyOption.vsync.isOn(in: settings) ? "1" : "0",
            "RENPY_DONT_USE_GL2": oldRenderer ? "1" : nil,
            "RENPY_RENDERER": oldRenderer ? "gles" : nil,
            "RENPY_RECOMPILE": RenPyOption.recompile.isOn(in: settings) ? "1" : nil,
            "RENPY_PATCHPATH": patches?.path,
        ]
    }
}
