import CRenPlayBridge
import UIKit

enum GodotError: LocalizedError {
    case noPack(String)
    case encrypted
    case unsupported(String)
    case dotNet
    case failed(Int32)

    var errorDescription: String? {
        switch self {
        case .noPack(let title):
            return "La carpeta de «\(title)» no existe o no tiene ningún paquete de Godot (.pck)."
        case .encrypted:
            return "El juego está cifrado: solo lo puede abrir su propio ejecutable."
        case .unsupported(let version):
            return "El juego usa Godot \(version), y JoiPlay abre los de Godot 3 y 4."
        case .dotNet:
            return "El juego está programado en C#, y en iOS Godot solo puede ejecutar los de GDScript."
        case .failed(let code):
            return "Godot no ha podido abrir el juego (código \(code)). Mira sus registros."
        }
    }
}

/// Uno de los motores de Godot que lleva la app. Cada uno abre los juegos de su versión y de las
/// anteriores de la misma rama, que es lo que garantiza Godot.
struct GodotEngine: Equatable {
    let name: String
    let version: String
    let major: Int
    /// Última versión menor que se abre con él.
    let lastMinor: Int

    static let all = [
        GodotEngine(name: "Godot36", version: "3.6.3", major: 3, lastMinor: .max),
        GodotEngine(name: "Godot44", version: "4.4.1", major: 4, lastMinor: 4),
        GodotEngine(name: "Godot48", version: "4.8", major: 4, lastMinor: .max),
    ]

    static func engine(for pack: GodotPack) -> GodotEngine? {
        all.first { $0.major == pack.major && pack.minor <= $0.lastMinor }
    }
}

struct GodotRuntime: RuntimeProvider {
    nonisolated static let types = ["godot3", "godot4", "godot"]
    nonisolated static let orientationKey = "godot_orientation"
    nonisolated static let compatibilityKey = "godot_compatibility"

    let info = RuntimeInfo(name: "Godot", package: "cyou.joiplay.runtime.godot", types: GodotRuntime.types,
                           version: GodotEngine.all.map(\.version).joined(separator: ", "))

    func canRun(_ type: String) -> Bool { info.types.contains(type) }

    func start(_ request: RuntimeLaunchRequest, status: @escaping (String) -> Void) async throws -> GameScreen {
        let game = request.game
        guard let pack = GodotPack.find(in: game.folderURL, execFile: game.execFile) else { throw GodotError.noPack(game.title) }
        guard let engine = GodotEngine.engine(for: pack) else { throw GodotError.unsupported(pack.version) }
        guard !pack.isEncrypted else { throw GodotError.encrypted }
        guard !Self.usesDotNet(game.folderURL) else { throw GodotError.dotNet }

        status("Godot \(engine.version)")
        let workspace = try GodotWorkspace(game: game, pack: pack)
        let library = try GodotLibrary(engine)
        NativeEngine.captureOutput(in: game.logsURL.appendingPathComponent("godot-consola.log"))
        RunningGame.begin(game.title)
        let code = try library.setUp(workspace, compatibility: request.settings.others[Self.compatibilityKey]?.boolValue == true)
        guard code == 0, let controller = library.viewController() else {
            RunningGame.end()
            throw GodotError.failed(code)
        }
        await GameStage.rotate(to: Self.orientation(for: request.settings, controller: controller))
        return GodotViewController(request: request, library: library, game: controller)
    }

    /// La que se ha elegido o, si no, la del juego: Godot la sabe después de leer sus ajustes.
    private static func orientation(for settings: Settings, controller: UIViewController) -> GameOrientation {
        if let chosen = settings.others[orientationKey].flatMap({ GameOrientation(rawValue: $0.stringValue) }) { return chosen }
        let supported = controller.supportedInterfaceOrientations
        if supported.isDisjoint(with: [.portrait, .portraitUpsideDown]) { return .landscape }
        return supported.isDisjoint(with: .landscape) ? .portrait : .any
    }

    /// Los juegos en C# llevan el código en bibliotecas de .NET fuera del paquete.
    nonisolated static func usesDotNet(_ folder: URL) -> Bool {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.contains { name in
            guard name.hasPrefix("data_") || name.hasSuffix("_Data") || name.hasPrefix("data.mono") else { return false }
            let inside = (try? fm.contentsOfDirectory(atPath: folder.appendingPathComponent(name).path)) ?? []
            return inside.contains { ["GodotSharp.dll", "Assemblies", "Mono"].contains($0) }
        }
    }
}

/// Carpeta desde la que arranca Godot: un enlace al paquete y los ajustes que pone JoiPlay, que el
/// motor lee de `override.cfg` al lado del paquete.
struct GodotWorkspace {
    let arguments: [String]
    let userFolder: URL
    let cacheFolder: URL

    init(game: Game, pack: GodotPack) throws {
        let fm = FileManager.default
        let folder = game.runtimeURL
        try? fm.removeItem(at: folder)
        cacheFolder = folder.appendingPathComponent("cache", isDirectory: true)
        userFolder = game.savesURL
        for folder in [folder, cacheFolder, userFolder, game.logsURL] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        let link = folder.appendingPathComponent("juego.pck")
        try fm.createSymbolicLink(at: link, withDestinationURL: pack.url)
        let own = try? String(contentsOf: pack.url.deletingLastPathComponent().appendingPathComponent("override.cfg"), encoding: .utf8)
        let log = game.logsURL.appendingPathComponent("godot.log")
        try Self.overrides(major: pack.major, log: log, own: own)
            .write(to: folder.appendingPathComponent("override.cfg"), atomically: true, encoding: .utf8)

        // El motor pasa a la carpeta de su ejecutable, que en el ordenador es la del juego.
        arguments = [game.folderURL.appendingPathComponent("juego").path, "--path", game.folder, "--main-pack", link.path]
    }

    /// - own: el `override.cfg` del juego, si lo trae.
    static func overrides(major: Int, log: URL, own: String?) -> String {
        let section = major >= 4 ? "debug" : "logging"
        return """
        _custom_features="s3tc,bptc"
        \(own ?? "")

        [application]

        run/flush_stdout_on_print=true

        [\(section)]

        file_logging/enable_file_logging=true
        file_logging/log_path="\(log.path)"

        """
    }
}

/// Funciones de `Native/Godot/GodotHost.h`.
@MainActor
struct GodotLibrary {
    private typealias SetFlag = @convention(c) (Bool) -> Void

    private let library: NativeEngine
    private let engine: GodotEngine

    init(_ engine: GodotEngine) throws {
        self.engine = engine
        library = try NativeEngine.open(engine.name, engine: "Godot \(engine.version)")
    }

    func setUp(_ workspace: GodotWorkspace, compatibility: Bool) throws -> Int32 {
        typealias SetUp = @convention(c) (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>, UnsafePointer<CChar>,
                                          UnsafePointer<CChar>, @Sendable @convention(c) () -> Void) -> Int32
        let setUp = try library.function("joi_godot_setup", as: SetUp.self)
        // El motor guarda estos punteros: no se liberan.
        let arguments = workspace.arguments + Self.driver(for: engine, compatibility: compatibility)
        let argv = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: arguments.count + 1)
        for (index, argument) in arguments.enumerated() { argv[index] = strdup(argument) }
        argv[arguments.count] = nil
        return setUp(Int32(arguments.count), argv, workspace.userFolder.path, workspace.cacheFolder.path) {
            DispatchQueue.main.async { MainActor.assumeIsolated { GodotViewController.gameDidQuit() } }
        }
    }

    /// El simulador no tiene los gráficos que pide el renderizador normal de Godot 4.
    private static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    private static func driver(for engine: GodotEngine, compatibility: Bool) -> [String] {
        guard compatibility || isSimulator else { return [] }
        return engine.major >= 4
            ? ["--rendering-method", "gl_compatibility", "--rendering-driver", "opengl3"]
            : ["--video-driver", "GLES2"]
    }

    func viewController() -> UIViewController? {
        typealias Get = @convention(c) () -> UnsafeMutableRawPointer?
        guard let pointer = try? library.function("joi_godot_view_controller", as: Get.self)() else { return nil }
        return Unmanaged<UIViewController>.fromOpaque(pointer).takeUnretainedValue()
    }

    func setActive(_ active: Bool) { try? library.function("joi_godot_set_active", as: SetFlag.self)(active) }
    func setBackground(_ background: Bool) { try? library.function("joi_godot_set_background", as: SetFlag.self)(background) }

    func key(_ key: GodotKey, down: Bool) {
        typealias Press = @convention(c) (Int32, Bool, Bool) -> Void
        try? library.function("joi_godot_key", as: Press.self)(key.code, key.isSpecial, down)
    }

    func finish() { try? library.function("joi_godot_finish", as: (@convention(c) () -> Void).self)() }
}

/// Tecla con la numeración de Godot. La de las especiales es la misma en Godot 3 y 4, sin el bit que
/// las distingue.
struct GodotKey: Equatable {
    let code: Int32
    let isSpecial: Bool

    init?(androidCode code: Int) {
        switch code {
        case 7...16: self.init(Int32(code - 7 + 48), false)
        case 29...54: self.init(Int32(code - 29 + 65), false)
        case 62: self.init(32, false)
        case 131...142: self.init(Int32(code - 131 + 0x1C), true)
        default:
            guard let special = Self.special[code] else { return nil }
            self.init(special, true)
        }
    }

    private init(_ code: Int32, _ isSpecial: Bool) {
        self.code = code
        self.isSpecial = isSpecial
    }

    private static let special: [Int: Int32] = [
        4: 0x01, 111: 0x01, 61: 0x02, AndroidKey.backspace: 0x04, AndroidKey.enter: 0x05, 112: 0x08,
        AndroidKey.home: 0x0D, 123: 0x0E, AndroidKey.left: 0x0F, AndroidKey.up: 0x10, AndroidKey.right: 0x11,
        AndroidKey.down: 0x12, 92: 0x13, 93: 0x14, 59: 0x15, 60: 0x15, 113: 0x16, 114: 0x16, 57: 0x18, 58: 0x18,
    ]
}
