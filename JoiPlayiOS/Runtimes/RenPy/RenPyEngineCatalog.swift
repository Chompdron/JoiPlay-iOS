import Foundation
import RenPlayCore

/// Motores Ren'Py incluidos en la app. Cada uno es un zip con Python y los scripts de Ren'Py en
/// `Engines/`, y un framework nativo en `Frameworks/`.
struct RenPyEngineCatalog {
    static let bundled = RenPyEngineCatalog(bundle: .main)

    /// De la versión más nueva a la más antigua.
    let engines: [EngineInfo]
    private let bundleURL: URL

    init(bundle: Bundle) {
        let bundleURL = bundle.bundleURL
        self.bundleURL = bundleURL
        let manifestURL = bundleURL.appendingPathComponent("Engines/engines-manifest.json")
        let manifest = (try? Data(contentsOf: manifestURL))
            .flatMap { try? JSONDecoder().decode(EngineManifest.self, from: $0) }
        // El manifiesto describe todos los motores publicados; la app puede llevar solo algunos.
        engines = (manifest?.engines ?? [])
            .filter {
                FileManager.default.fileExists(atPath: Self.archiveURL(for: $0, in: bundleURL).path)
                    && FileManager.default.fileExists(atPath: Self.frameworkURL(for: $0, in: bundleURL).path)
            }
            .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }

    func archiveURL(for engine: EngineInfo) -> URL { Self.archiveURL(for: engine, in: bundleURL) }
    func frameworkURL(for engine: EngineInfo) -> URL { Self.frameworkURL(for: engine, in: bundleURL) }

    /// El motor elegido a mano o, si no, el más parecido a la versión con que se hizo el juego.
    func engine(for folder: URL, preferred: String?) -> EngineInfo? {
        if let chosen = engines.first(where: { $0.version == preferred }) { return chosen }
        return EngineSelector.selectEngine(
            detected: RenPyVersionDetector.detectVersion(in: folder), available: engines, strategy: .accurate)
    }

    private static func archiveURL(for engine: EngineInfo, in bundle: URL) -> URL {
        bundle.appendingPathComponent("Engines/\(engine.engineArchive)")
    }

    private static func frameworkURL(for engine: EngineInfo, in bundle: URL) -> URL {
        bundle.appendingPathComponent("Frameworks/\(engine.frameworkName).framework/\(engine.frameworkName)")
    }
}
