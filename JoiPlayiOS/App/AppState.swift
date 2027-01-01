import RenPlayCore
import UIKit

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    /// Tarea en curso: tapa la interfaz mientras dura.
    struct Activity {
        var title: String
        var detail = ""
        var fraction: Double?
    }

    struct Message: Identifiable {
        let id = UUID()
        var title: String
        var text: String
        var actionTitle: String?
        var action: () -> Void = {}
    }

    struct PasswordRequest: Identifiable {
        let id = UUID()
        var url: URL
        /// Juego al que se añade el archivo; `nil` si es un juego nuevo.
        var patching: Game?
        var wasWrong: Bool
    }

    struct OpenGame: Identifiable {
        var id: String { game.id }
        var game: Game
        var screen: GameScreen
    }

    @Published private(set) var games: [Game] = []
    @Published var settings: Settings {
        didSet { if settings != oldValue { report { try SettingsStore.save(settings) } } }
    }
    @Published private(set) var activity: Activity? {
        // Con la pantalla bloqueada iOS pausa la app, y un juego grande tarda minutos en importarse.
        didSet { UIApplication.shared.isIdleTimerDisabled = activity != nil }
    }
    @Published var message: Message?
    @Published var passwordRequest: PasswordRequest?
    @Published var openGame: OpenGame?
    /// Juego ya empaquetado que falta compartir.
    @Published var exported: SharedFile?

    let renpy = RenPyRuntime()
    private let runtimes = RuntimeManager.shared

    private init() {
        settings = Settings.defaults()
        if runtimes.providers.isEmpty {
            runtimes.register(renpy)
            runtimes.register(WebRuntime())
            runtimes.register(RPGMakerRuntime())
            runtimes.register(GodotRuntime())
            runtimes.register(RuffleRuntime())
        }
        report { try Paths.bootstrap() }
        report { settings = try SettingsStore.load() }
        report { games = try GameMapStore.load() }
        addNewFolders()
        let crashed = RunningGame.takeCrashed()
        if let result = RenPyTool.takeLastResult() {
            message = Message(title: "Ren'Py", text: result)
        } else if let crashed {
            message = Message(
                title: "«\(crashed)» se cerró de golpe",
                text: "Si se repite, mira los ajustes del juego y sus registros. En los de Ren'Py prueba con «Usar menos memoria» o con el «Modo seguro».")
        }
    }

    // MARK: - Biblioteca

    /// Añade los juegos copiados a mano en `JoiPlay/games`. Devuelve cuántos eran.
    @discardableResult
    func addNewFolders() -> Int {
        let folders = GameImporter.newFolders(besides: games)
        for folder in folders { add(GameImporter.describe(folder, id: folder.lastPathComponent)) }
        return folders.count
    }

    func rename(_ game: Game, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        update(game) { $0.title = title }
    }

    func setCover(_ image: Data, for game: Game) {
        report {
            // Con un nombre nuevo cada vez, la biblioteca nota el cambio.
            let prefix = "joiplay-cover-"
            let name = prefix + UUID().uuidString
            try image.write(to: game.folderURL.appendingPathComponent(name), options: .atomic)
            if let old = game.icon, old.hasPrefix(prefix) {
                try? FileManager.default.removeItem(at: game.folderURL.appendingPathComponent(old))
            }
            update(game) { $0.icon = name }
        }
    }

    /// Borra el juego, pero deja una copia de las partidas por si se vuelve a añadir.
    func delete(_ game: Game) {
        _ = try? SaveManager().createBackup(of: game.savesURL, to: backupsURL(for: game), maxBackups: 3, skipIfUnchanged: true)
        report {
            if FileManager.default.fileExists(atPath: game.folder) {
                try FileManager.default.removeItem(at: game.folderURL)
            }
            for extra in [game.logsURL, game.runtimeURL] { try? FileManager.default.removeItem(at: extra) }
            games.removeAll { $0.id == game.id }
            try GameMapStore.save(games)
        }
    }

    func backupsURL(for game: Game) -> URL {
        Paths.backups.appendingPathComponent(game.id, isDirectory: true)
    }

    private func add(_ game: Game) {
        games.removeAll { $0.id == game.id }
        games.append(game)
        games.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        report { try GameMapStore.save(games) }
    }

    private func update(_ game: Game, _ change: (inout Game) -> Void) {
        guard var changed = games.first(where: { $0.id == game.id }) else { return }
        change(&changed)
        add(changed)
    }

    // MARK: - Importar

    func importItems(_ urls: [URL]) {
        Task { for url in urls { await importItem(url) } }
    }

    /// Añade parches, traducciones o mods a un juego.
    func installPatches(_ urls: [URL], into game: Game) {
        Task { for url in urls { await importItem(url, patching: game) } }
    }

    func retryImport(_ request: PasswordRequest, password: String) {
        Task { await importItem(request.url, patching: request.patching, password: password) }
    }

    private func importItem(_ url: URL, patching game: Game? = nil, password: String? = nil) async {
        activity = Activity(title: "Importando \(url.lastPathComponent)", fraction: 0)
        defer { activity = nil }
        let progress = progressHandler()
        do {
            if let game {
                let count = try await Task.detached(priority: .userInitiated) {
                    try GameImporter.installPatch(at: url, into: game, password: password, progress: progress)
                }.value
                message = Message(title: game.title, text: "Archivos copiados de \(url.lastPathComponent): \(count).")
            } else {
                add(try await Task.detached(priority: .userInitiated) {
                    try GameImporter.importItem(at: url, password: password, progress: progress)
                }.value)
            }
            // Lo que otra app envía a JoiPlay llega como copia: ya no hace falta.
            if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
        } catch ArchiveError.encryptedArchive {
            passwordRequest = PasswordRequest(url: url, patching: game, wasWrong: false)
        } catch ArchiveError.wrongArchivePassword {
            passwordRequest = PasswordRequest(url: url, patching: game, wasWrong: password != nil)
        } catch {
            message = Message(title: "No se ha podido importar", text: Self.describe(error))
        }
    }

    // MARK: - Jugar y herramientas

    /// Abre un juego desde un atajo. Si ya hay uno en marcha, se queda en él.
    func launch(id: String) {
        guard openGame == nil else { return }
        if let game = games.first(where: { $0.id == id }) {
            launch(game)
        } else {
            message = Message(title: "Atajo", text: "Ese juego ya no está en la biblioteca.")
        }
    }

    func launch(_ game: Game, saveSlot: String? = nil) {
        run("Abriendo \(game.title)") { [self] status in
            guard let runtime = runtimes.runtime(for: game.type) else {
                throw RuntimeError.unsupportedType(game.type)
            }
            update(game) { $0.playCount = ($0.playCount ?? 0) + 1 }
            let request = runtimes.makeLaunchRequest(game: game, settings: settings, saveSlot: saveSlot)
            let screen = try await runtime.start(request, status: status)
            screen.onExit = { [self] in openGame = nil }
            openGame = OpenGame(game: game, screen: screen)
        }
    }

    func unpack(_ game: Game, deletingArchives: Bool) {
        guard activity == nil else { return }
        activity = Activity(title: "Desempaquetando \(game.title)", fraction: 0)
        let progress = progressHandler()
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                RenPyArchives.unpack(game, deletingArchives: deletingArchives, progress: progress)
            }.value
            activity = nil
            var text = "Archivos desempaquetados: \(result.unpacked)."
            if result.failed > 0 { text += " Con \(result.failed) no se ha podido." }
            guard !result.unreadable.isEmpty else {
                message = Message(title: game.title, text: text)
                return
            }
            text += " No se han podido leer: \(result.unreadable.joined(separator: ", "))."
                + "\n\nEl motor del juego quizá sí pueda. JoiPlay se cerrará al terminar."
            message = Message(title: game.title, text: text, actionTitle: "Usar el motor") { [self] in
                runTool(deletingArchives ? .unpackAndDelete : .unpack, on: game)
            }
        }
    }

    func export(_ game: Game) {
        guard activity == nil else { return }
        activity = Activity(title: "Exportando \(game.title)", fraction: 0)
        let progress = progressHandler()
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Swift.Result { try GameExporter.export(game, progress: progress) }
            }.value
            activity = nil
            report { exported = SharedFile(url: try result.get()) }
        }
    }

    func confirmDecompile(_ game: Game) {
        message = Message(
            title: "¿Descompilar \(game.title)?",
            text: "Crea los .rpy que falten a partir de los .rpyc. JoiPlay se cerrará al terminar; al volver a abrirla verás el resultado.",
            actionTitle: "Descompilar"
        ) { [weak self] in self?.runTool(.decompile, on: game) }
    }

    private func runTool(_ tool: RenPyTool, on game: Game) {
        run(tool.progressText) { [self] status in
            try await renpy.run(tool, runtimes.makeLaunchRequest(game: game, settings: settings), status: status)
        }
    }

    private func run(_ title: String, _ work: @escaping (@escaping (String) -> Void) async throws -> Void) {
        guard activity == nil else { return }
        activity = Activity(title: title)
        Task { [self] in
            do {
                try await work { [weak self] in self?.activity?.detail = $0 }
            } catch {
                message = Message(title: "No se ha podido abrir", text: Self.describe(error))
            }
            activity = nil
        }
    }

    // MARK: - Avisos

    func report(_ work: () throws -> Void) {
        do { try work() } catch { message = Message(title: "Error", text: Self.describe(error)) }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ArchiveError.unsupportedArchiveFormat(let format):
            return format.isEmpty ? "No es un archivo comprimido." : "JoiPlay no puede abrir archivos .\(format)."
        case ArchiveError.encryptedArchive, ArchiveError.wrongArchivePassword:
            return "El archivo tiene contraseña."
        case ArchiveError.unsafePath:
            return "El archivo intenta escribir fuera de la carpeta del juego. No se ha importado."
        case let error as ArchiveError:
            return "El archivo está dañado o incompleto. (\(error.localizedDescription))"
        default:
            return error.localizedDescription
        }
    }

    /// Los avisos llegan miles de veces por segundo desde otro hilo: basta con diez.
    private func progressHandler() -> @Sendable (Double, String) -> Void {
        let limiter = RateLimiter()
        return { [weak self] fraction, name in
            guard limiter.allows() else { return }
            Task { @MainActor [weak self] in
                guard self?.activity?.fraction != nil else { return }
                self?.activity?.fraction = fraction
                self?.activity?.detail = (name as NSString).lastPathComponent
            }
        }
    }
}

private final class RateLimiter: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date.distantPast

    func allows() -> Bool {
        lock.withLock {
            let now = Date()
            guard now.timeIntervalSince(last) >= 0.1 else { return false }
            last = now
            return true
        }
    }
}
