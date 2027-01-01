import Foundation

/// Juegos HTML en WKWebView. `construct` (package.nw) y `electron` (app.asar) no están aquí porque
/// antes hay que desempaquetarlos.
struct WebRuntime: RuntimeProvider {
    nonisolated static let types = ["html", "rpgmmv", "rpgmmz", "tyrano", "twine"]

    let info = RuntimeInfo(name: "HTML/Web", package: "cyou.joiplay.joiplay", types: WebRuntime.types, version: "1.0.0")

    func canRun(_ type: String) -> Bool { info.types.contains(type) }

    func start(_ request: RuntimeLaunchRequest, status: @escaping (String) -> Void) async throws -> GameScreen {
        WebGameViewController(request: request)
    }
}
