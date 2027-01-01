import CryptoKit
import Foundation

enum RuffleError: LocalizedError {
    case noMovie(String)

    var errorDescription: String? {
        switch self {
        case .noMovie(let title): return "La carpeta de «\(title)» no existe o no tiene ningún archivo .swf."
        }
    }
}

/// Juegos de Flash. Ruffle es un motor para navegadores: se abre en la misma pantalla que los juegos
/// web, así que no tiene el límite de uno por sesión de los motores nativos.
struct RuffleRuntime: RuntimeProvider {
    nonisolated static let types = ["flash", "ruffle"]
    nonisolated static let version = "nightly 2027-01-01"

    /// Archivos de Ruffle, si esta compilación los lleva.
    nonisolated static var folder: URL? {
        let folder = Bundle.main.resourceURL?.appendingPathComponent("Ruffle", isDirectory: true)
        return folder.flatMap { FileManager.default.fileExists(atPath: $0.appendingPathComponent("ruffle.js").path) ? $0 : nil }
    }

    let info = RuntimeInfo(name: "Ruffle", package: "cyou.joiplay.runtime.ruffle", types: RuffleRuntime.types, version: RuffleRuntime.version)

    func canRun(_ type: String) -> Bool { info.types.contains(type) }

    func start(_ request: RuntimeLaunchRequest, status: @escaping (String) -> Void) async throws -> GameScreen {
        guard let movie = Self.movie(in: request.game.folderURL, execFile: request.game.execFile) else {
            throw RuffleError.noMovie(request.game.title)
        }
        return WebGameViewController(request: request, page: .ruffle(movie: movie, request: request))
    }

    /// El elegido, el que tiene nombre de principal o el que se llama como el ejecutable; si no, el más
    /// grande: los demás suelen ser partes que carga él.
    nonisolated static func movie(in folder: URL, execFile: String? = nil) -> String? {
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)) ?? [])
            .map { (name: $0.lastPathComponent, size: (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            .sorted { $0.size > $1.size }
            .map { $0.name }
        func base(_ name: String) -> String { (name as NSString).deletingPathExtension.lowercased() }
        func has(_ ext: String, _ name: String) -> Bool { (name as NSString).pathExtension.lowercased() == ext }

        if let execFile, has("swf", execFile),
           FileManager.default.fileExists(atPath: folder.appendingPathComponent(execFile).path) { return execFile }
        let movies = files.filter { has("swf", $0) }
        let mainNames = ["main", "index", "game"] + files.filter { has("exe", $0) }.map(base)
        return movies.first { mainNames.contains(base($0)) } ?? movies.first
    }
}

extension WebGamePage {
    private static let folder = "__ruffle__"

    @MainActor static func ruffle(movie: String, request: RuntimeLaunchRequest) -> WebGamePage {
        // Ruffle guarda las partidas en el almacenamiento de la página, separado por dominio.
        let digest = SHA256.hash(data: Data(request.game.id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let host = "flash-" + digest
        let url = WebGameViewController.url(forPath: movie, host: host)
        return WebGamePage(
            host: host,
            path: "\(folder)/jugar.html",
            files: ["\(folder)/jugar.html": Data(html(url: url, settings: request.settings).utf8)],
            folders: RuffleRuntime.folder.map { [folder: $0] } ?? [:])
    }

    static func configuration(for settings: Settings) -> [String: Any] {
        func value(_ key: String, _ fallback: String) -> String { settings.ruffle[key]?.stringValue ?? fallback }
        // Los nombres de Android van en minúsculas.
        let scale = ["showAll", "noBorder", "exactFit", "noScale"]
            .first { $0.lowercased() == value("scaleMode", "showall").lowercased() } ?? "showAll"
        return [
            "autoplay": "on", "unmuteOverlay": "hidden", "splashScreen": false, "contextMenu": "off",
            "polyfills": false, "upgradeToHttps": false, "warnOnUnsupportedContent": false, "logLevel": "warn",
            "letterbox": value("letterbox", "on"), "quality": value("quality", "high"), "scale": scale,
        ]
    }

    private static func html(url: URL?, settings: Settings) -> String {
        var options = configuration(for: settings)
        options["url"] = url?.absoluteString ?? ""
        // Lo que carga el juego se busca en su carpeta, no en la de esta página.
        options["base"] = url?.deletingLastPathComponent().absoluteString ?? ""
        let json = (try? JSONSerialization.data(withJSONObject: options)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
        <style>html, body { margin: 0; height: 100%; background: #000; overflow: hidden }
        ruffle-player { display: block; width: 100%; height: 100% }</style>
        <script src="/\(folder)/ruffle.js"></script></head><body><script>
        const player = window.RufflePlayer.newest().createPlayer();
        document.body.appendChild(player);
        // Ruffle solo atiende el teclado con el foco puesto, y los botones del mando no están en la página.
        // Al salir el teclado o un menú de iOS lo da por perdido, aunque siga siendo el elemento activo.
        addEventListener("keydown", () => {
          if (document.activeElement !== player) player.focus({ preventScroll: true });
          player.dispatchEvent(new FocusEvent("focusin", { bubbles: true }));
        }, true);
        player.ruffle().load(\(json));
        </script></body></html>
        """
    }
}
