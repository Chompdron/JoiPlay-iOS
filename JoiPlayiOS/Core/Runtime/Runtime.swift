import UIKit

/// Equivalente a `RuntimeInfo` + contrato `Intent action cyou.joiplay.runtime.<type>.run`.
struct RuntimeInfo: Identifiable, Hashable {
    var id: String { package }
    var name: String
    var package: String
    var types: [String]
    var version: String
}

struct RuntimeLaunchRequest {
    var game: Game
    /// Ajustes globales con los del juego por encima.
    var settings: Settings
    /// Partida que se carga al arrancar. Solo Ren'Py.
    var saveSlot: String?
    var preloadScripts: [String] = []
    var postloadScripts: [String] = []
    var customScript: String?
}

/// Controlador de un juego en marcha. Avisa con `onExit` cuando hay que cerrarlo.
protocol GameScreen: UIViewController {
    var onExit: (() -> Void)? { get set }
}

@MainActor
protocol RuntimeProvider {
    var info: RuntimeInfo { get }
    func canRun(_ type: String) -> Bool
    /// Prepara el juego y devuelve el controlador que lo muestra a pantalla completa. Ren'Py nunca
    /// devuelve: ocupa la pantalla y cierra la app al salir del juego, o lanza un error.
    func start(_ request: RuntimeLaunchRequest, status: @escaping (String) -> Void) async throws -> GameScreen
}

enum RuntimeError: LocalizedError {
    case unsupportedType(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedType(let type):
            return "JoiPlay para iOS todavía no puede abrir juegos de tipo «\(type)»."
        }
    }
}
