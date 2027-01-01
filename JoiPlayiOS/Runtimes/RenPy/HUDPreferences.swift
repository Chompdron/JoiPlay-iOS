import CRenPlayBridge
import Foundation
import RenPlayCore

/// Lo que se cambia desde el panel del juego: vale para todos los juegos de Ren'Py.
struct HUDPreferences: Codable, Equatable {
    var opacity = 0.85
    var showFPS = false
    var showQuickBar = false
    var mouseSpeed = 1.0
    var screenshotMode = 0
    var volume = 1.0
    var gestures = GestureProfile()

    // En un archivo y no en UserDefaults: al salir de un juego el proceso termina sin esperar a
    // que UserDefaults escriba en disco.
    private static var fileURL: URL { Paths.configuration.appendingPathComponent("hud.json") }

    static func load() -> HUDPreferences {
        (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(HUDPreferences.self, from: $0) }
            ?? HUDPreferences()
    }

    static func update(_ change: (inout HUDPreferences) -> Void) {
        var preferences = load()
        change(&preferences)
        try? JSONEncoder().encode(preferences).write(to: fileURL, options: .atomic)
    }
}

extension GestureProfile {
    func apply() {
        renplay_configure_gestures(
            isEnabled ? 1 : 0,
            twoFingerTap.bridgeCommand,
            threeFingerTap.bridgeCommand,
            twoFingerSwipeLeft.bridgeCommand,
            twoFingerSwipeRight.bridgeCommand,
            twoFingerSwipeUp.bridgeCommand,
            twoFingerSwipeDown.bridgeCommand
        )
    }
}

extension GestureAction {
    var spanishName: String {
        switch self {
        case .none: return "Nada"
        case .saveMenu: return "Menú de guardar"
        case .loadMenu: return "Menú de cargar"
        case .gameMenu: return "Menú del juego"
        case .historyMenu: return "Historial"
        case .preferencesMenu: return "Ajustes del juego"
        case .rollback: return "Retroceder"
        case .toggleSkip: return "Saltar texto"
        case .autoForward: return "Avance automático"
        case .hideUI: return "Ocultar diálogo"
        case .quickSave: return "Guardado rápido"
        case .quickLoad: return "Carga rápida"
        case .screenshot: return "Captura de pantalla"
        case .toggleKeyboard: return "Teclado"
        case .toggleHUD: return "Panel de JoiPlay"
        }
    }
}
