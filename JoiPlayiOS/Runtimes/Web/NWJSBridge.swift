import Foundation

/// Stub del puente `NWJSApi` (48 métodos en `cyou.joiplay.joiplay.html.n`).
/// Se invoca síncronamente desde JS vía `prompt()` (ver `WebGameViewController`).
/// Implementar aquí fs/YAML/JSON/ZIP/HTTP/AES/clipboard/diálogos.
final class NWJSBridge {
    static let shared = NWJSBridge()

    private(set) var game: Game?

    private init() {}

    func invoke(method: String, argsJSON: String, game: Game) -> String {
        self.game = game
        let base = URL(fileURLWithPath: game.folder)
        let args = (try? JSONSerialization.jsonObject(with: Data(argsJSON.utf8))) as? [Any] ?? []
        switch method {
        case "execDir":
            return Self.json(base.path)
        case "existsSync":
            if let p = args.first as? String {
                return Self.json(FileManager.default.fileExists(atPath: resolve(p, base).path))
            }
            return Self.json(false)
        case "readFileSync":
            if let p = args.first as? String,
               let s = try? String(contentsOf: resolve(p, base), encoding: .utf8) {
                return Self.json(s)
            }
            return Self.json(NSNull())
        case "writeFileSync":
            if args.count >= 2, let p = args[0] as? String, let content = args[1] as? String {
                try? content.write(to: resolve(p, base), atomically: true, encoding: .utf8)
                return Self.json(true)
            }
            return Self.json(false)
        default:
            return Self.json(NSNull())
        }
    }

    private func resolve(_ path: String, _ base: URL) -> URL {
        path.hasPrefix("/") ? URL(fileURLWithPath: path) : base.appendingPathComponent(path)
    }

    static func json(_ value: Any) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
           let s = String(data: data, encoding: .utf8), s.count >= 2 {
            return String(s.dropFirst().dropLast())
        }
        return "null"
    }
}
