import Foundation
import RenPlayCore

@MainActor
final class RenPyRuntime: RuntimeProvider {
    let info: RuntimeInfo
    let catalog: RenPyEngineCatalog
    private let launcher: RenPyLauncher

    init(catalog: RenPyEngineCatalog = .bundled) {
        self.catalog = catalog
        launcher = RenPyLauncher(catalog: catalog)
        info = RuntimeInfo(name: "Ren'Py", package: "cyou.joiplay.runtime.renpy", types: ["renpy", "renpy7", "renpy8"],
                           version: catalog.engines.first?.version ?? "")
    }

    func canRun(_ type: String) -> Bool { info.types.contains(type) }

    func start(_ request: RuntimeLaunchRequest, status: @escaping (String) -> Void) async throws -> GameScreen {
        try await launch(request, tool: nil, status: status)
    }

    /// Ejecuta una herramienta con el mismo motor que usa el juego.
    func run(_ tool: RenPyTool, _ request: RuntimeLaunchRequest, status: @escaping (String) -> Void) async throws -> Never {
        try await launch(request, tool: tool, status: status)
    }

    private func launch(_ request: RuntimeLaunchRequest, tool: RenPyTool?,
                        status: @escaping (String) -> Void) async throws -> Never {
        let preferred = request.settings.renpy[RenPyEnvironment.engineKey]?.stringValue
        guard let engine = catalog.engine(for: request.game.folderURL, preferred: preferred) else {
            throw RenPyLaunchError.noEngine
        }
        let launch = RenPyLaunch(game: request.game, engine: engine, settings: request.settings,
                                 saveSlot: request.saveSlot, tool: tool)
        try await launcher.launch(launch, status: status)
    }
}
