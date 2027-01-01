import Foundation

/// Juegos HTML en WKWebView. `construct` (package.nw) y `electron` (app.asar) no están aquí porque
/// antes hay que desempaquetarlos.
struct WebRuntime: RuntimeProvider {
    nonisolated static let types = ["html", "rpgmmv", "rpgmmz", "tyrano", "twine"]

    let info = RuntimeInfo(name: "HTML/Web", package: "cyou.joiplay.joiplay", types: WebRuntime.types, version: "1.0.0")

    func canRun(_ type: String) -> Bool { info.types.contains(type) }

    func start(_ request: RuntimeLaunchRequest, status: @escaping (String) -> Void) async throws -> GameScreen {
        let version = request.game.type == "rpgmmz" ? "Chrome/80.0.3987.163" : "NWjs/0.32.0 Chrome/61.0.3163.100"
        return WebGameViewController(request: request, page: WebGamePage(
            path: WebGameViewController.entryPath(for: request.game),
            userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) \(version) Safari/537.36"))
    }
}
