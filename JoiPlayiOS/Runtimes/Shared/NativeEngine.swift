import Darwin
import Foundation

enum NativeEngineError: LocalizedError {
    case alreadyUsed(String)
    case missing(String)
    case broken(String)

    var errorDescription: String? {
        switch self {
        case .alreadyUsed(let engine):
            return "Ya se ha usado el motor de \(engine) desde que abriste JoiPlay. Cierra la app del todo y ábrela de nuevo para jugar."
        case .missing(let name):
            return "Esta compilación de JoiPlay no incluye el motor \(name)."
        case .broken(let detail):
            return "No se ha podido cargar el motor. (\(detail))"
        }
    }
}

/// Motor incrustado en la app que se abre al lanzar un juego. Ninguno se puede descargar ni volver a
/// iniciar: cada sesión de JoiPlay admite uno, y la app se cierra al salir del juego.
@MainActor
struct NativeEngine {
    /// Motor que ya ha ocupado esta sesión.
    private(set) static var used: String?

    private let handle: UnsafeMutableRawPointer

    /// Lanza un error si la sesión ya es de otro motor.
    static func claim(_ engine: String) throws {
        if let used, used != engine { throw NativeEngineError.alreadyUsed(used) }
        used = engine
    }

    /// - engine: nombre para los avisos.
    static func open(_ name: String, engine: String) throws -> NativeEngine {
        if let used { throw NativeEngineError.alreadyUsed(used) }
        guard let binary = url(of: name) else { throw NativeEngineError.missing(engine) }
        guard let handle = dlopen(binary.path, RTLD_NOW | RTLD_LOCAL) else {
            throw NativeEngineError.broken(String(cString: dlerror()))
        }
        used = engine
        return NativeEngine(handle: handle)
    }

    /// Binario del marco, si esta compilación lo lleva.
    nonisolated static func url(of name: String) -> URL? {
        let binary = Bundle.main.privateFrameworksURL?.appendingPathComponent("\(name).framework/\(name)")
        return binary.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    func function<T>(_ name: String, as type: T.Type = T.self) throws -> T {
        guard let symbol = dlsym(handle, name) else { throw NativeEngineError.broken(name) }
        return unsafeBitCast(symbol, to: type)
    }

    /// Lo que escriben el motor y el juego en la consola pasa a un registro.
    static func captureOutput(in file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Cada uno escribe al final: el motor también puede abrir este archivo por su cuenta.
        try? FileManager.default.removeItem(at: file)
        guard freopen(file.path, "a", stdout) != nil else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        dup2(fileno(stdout), fileno(stderr))
    }

    /// Termina la app sin esperar a los hilos del motor.
    static func exitApp() -> Never {
        RunningGame.end()
        fflush(nil)
        Darwin._exit(0)
    }
}
