import Foundation
import RenPlayCore

/// Herramientas de JoiPlay que necesitan el propio motor: un script que se copia a la carpeta
/// `game` del juego, hace su trabajo mientras Ren'Py arranca y cierra el motor.
enum RenPyTool: String, Codable {
    case unpack
    case unpackAndDelete
    case decompile

    private static let helpers = ["xde.rpy", "xde.rpyc", "xun.rpy", "xun.rpyc"]

    private struct Record: Codable {
        var tool: RenPyTool
        var title: String
        var gameFolder: String
        var logs: String
    }

    static func resource(_ name: String) -> URL {
        Bundle.main.bundleURL.appendingPathComponent("RenPy/\(name)")
    }

    private static var recordURL: URL { Paths.configuration.appendingPathComponent("pending-tool.json") }
    private static func scripts(of folder: URL) -> URL { folder.appendingPathComponent("game", isDirectory: true) }

    var progressText: String {
        switch self {
        case .unpack, .unpackAndDelete: return "Desempaquetando. JoiPlay se cerrará al terminar."
        case .decompile: return "Descompilando. JoiPlay se cerrará al terminar."
        }
    }

    /// El formato .rpyc cambia con la versión del motor.
    func script(for engine: EngineInfo) -> String {
        guard self == .decompile else { return "xde.rpy" }
        if engine.version.compare("8", options: .numeric) == .orderedAscending { return "xun1.rpy" }
        return engine.version.compare("8.4", options: .numeric) == .orderedAscending ? "xun2.rpy" : "xun3.rpy"
    }

    func install(in game: Game, engine: EngineInfo) throws {
        let folder = Self.scripts(of: game.folderURL)
        guard let script = try? Data(contentsOf: Self.resource(script(for: engine))) else {
            throw RenPyLaunchError.missingResource(script(for: engine))
        }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("unrpyc.log.txt"))
        try script.write(to: folder.appendingPathComponent(self == .decompile ? "xun.rpy" : "xde.rpy"), options: .atomic)
        let record = Record(tool: self, title: game.title, gameFolder: game.folder, logs: game.logsURL.path)
        try JSONEncoder().encode(record).write(to: Self.recordURL, options: .atomic)
    }

    func setEnvironment() {
        if self == .unpackAndDelete { setenv("JOIPLAY_UNPACK_DELETE", "1", 1) }
        if self == .decompile { setenv("JOIPLAY_UNRPYC_PATH", Self.resource("unrpyc").path, 1) }
    }

    /// Si la app se cierra antes de que el script se borre a sí mismo, el juego lo repetiría.
    static func removeHelpers(from game: Game) {
        for name in helpers {
            try? FileManager.default.removeItem(at: scripts(of: game.folderURL).appendingPathComponent(name))
        }
    }

    /// Resultado de la última herramienta, para mostrarlo al volver a abrir la app.
    static func takeLastResult() -> String? {
        guard let data = try? Data(contentsOf: recordURL) else { return nil }
        try? FileManager.default.removeItem(at: recordURL)
        guard let record = try? JSONDecoder().decode(Record.self, from: data) else { return nil }
        let folder = URL(fileURLWithPath: Paths.relocated(record.gameFolder), isDirectory: true)
        let log = record.tool == .decompile
            ? scripts(of: folder).appendingPathComponent("unrpyc.log.txt")
            : URL(fileURLWithPath: record.logs).appendingPathComponent("renplay_session.log")
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return summary(of: record.tool, title: record.title, log: text)
    }

    static func summary(of tool: RenPyTool, title: String, log: String) -> String {
        let counts = tool == .decompile ? decompiledCounts(log) : unpackedCounts(log)
        let action = tool == .decompile ? "descompilar" : "desempaquetar"
        guard let (done, failed) = counts, done + failed > 0 else {
            return "No se ha podido \(action) «\(title)» o no había nada que hacer. Mira el registro del juego."
        }
        let verb = tool == .decompile ? "descompilado" : "desempaquetado"
        let result = (done == 1 ? "Se ha \(verb) 1 archivo" : "Se han \(verb) \(done) archivos") + " de «\(title)»."
        return failed == 0 ? result : result + " Con \(failed) no se ha podido."
    }

    private static func unpackedCounts(_ log: String) -> (Int, Int)? {
        log.firstMatch(of: #/JoiPlay: unpacked (\d+) files, (\d+) failed/#).map { (Int($0.1) ?? 0, Int($0.2) ?? 0) }
    }

    /// xun1 y xun2 escriben "Decompiled …" y "Failed at decompiling …"; xun3, "OK …" y "ERROR …".
    private static func decompiledCounts(_ log: String) -> (Int, Int)? {
        let lines = log.split(separator: "\n")
        func count(_ prefixes: [String]) -> Int { lines.filter { line in prefixes.contains { line.hasPrefix($0) } }.count }
        return (count(["Decompiled ", "OK "]), count(["Failed at decompiling ", "ERROR "]))
    }
}
