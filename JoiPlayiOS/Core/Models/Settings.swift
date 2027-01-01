import Foundation

/// Valor de los mapas de `Settings`. En el JSON es el `PrimitiveData` de Android: un objeto con
/// las tres claves siempre presentes, `{"int": null, "string": null, "boolean": true}`.
enum PrimitiveValue: Codable, Hashable {
    case string(String)
    case int(Int)
    case bool(Bool)
    case null

    private enum CodingKeys: String, CodingKey {
        case int, string, boolean
    }

    init(from decoder: Decoder) throws {
        if let object = try? decoder.container(keyedBy: CodingKeys.self) {
            if let v = try object.decodeIfPresent(Bool.self, forKey: .boolean) { self = .bool(v) }
            else if let v = try object.decodeIfPresent(Int.self, forKey: .int) { self = .int(v) }
            else if let v = try object.decodeIfPresent(String.self, forKey: .string) { self = .string(v) }
            else { self = .null }
            return
        }
        // Valores sueltos: así los guardaba la primera versión para iOS.
        let single = try decoder.singleValueContainer()
        if let v = try? single.decode(Bool.self) { self = .bool(v) }
        else if let v = try? single.decode(Int.self) { self = .int(v) }
        else if let v = try? single.decode(String.self) { self = .string(v) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        var int: Int?
        var string: String?
        var boolean: Bool?
        switch self {
        case .int(let v): int = v
        case .string(let v): string = v
        case .bool(let v): boolean = v
        case .null: break
        }
        // `encode`, no `encodeIfPresent`: Android rechaza el objeto si falta alguna clave.
        try c.encode(int, forKey: .int)
        try c.encode(string, forKey: .string)
        try c.encode(boolean, forKey: .boolean)
    }

    var boolValue: Bool {
        switch self {
        case .bool(let v): return v
        case .int(let v): return v != 0
        case .string(let v): return v == "true" || v == "1"
        case .null: return false
        }
    }

    var intValue: Int? {
        switch self {
        case .int(let v): return v
        case .string(let v): return Int(v)
        case .bool(let v): return v ? 1 : 0
        case .null: return nil
        }
    }

    var stringValue: String {
        switch self {
        case .string(let v): return v
        case .int(let v): return String(v)
        case .bool(let v): return v ? "true" : "false"
        case .null: return ""
        }
    }
}

struct ThemeConfig: Codable, Hashable {
    var theme: String?
    var primaryColor: String?
    var secondaryColor: String?
}

struct Settings: Codable, Hashable {
    var app: [String: PrimitiveValue] = [:]
    var essentials: [String: PrimitiveValue] = [:]
    var gamepad: [String: PrimitiveValue] = [:]
    var html: [String: PrimitiveValue] = [:]
    var others: [String: PrimitiveValue] = [:]
    var renpy: [String: PrimitiveValue] = [:]
    var rpg: [String: PrimitiveValue] = [:]
    var ruffle: [String: PrimitiveValue] = [:]
    var theme: ThemeConfig?

    /// Minutos sin usar un juego para cerrarlo; 0 es nunca. Son las opciones de Android.
    static let screenTimeouts = [0, 5, 10, 15, 30, 45, 60]
    var screenTimeout: Int {
        get { app["screenTimeout"]?.intValue ?? 0 }
        set { app["screenTimeout"] = .int(newValue) }
    }

    /// Android guarda en `sort` el texto traducido de su menú, así que aquí la clave es otra.
    var librarySort: LibrarySort {
        get { app["library_sort"].flatMap { LibrarySort(rawValue: $0.stringValue) } ?? .title }
        set { app["library_sort"] = .string(newValue.rawValue) }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func map(_ key: CodingKeys) throws -> [String: PrimitiveValue] {
            try c.decodeIfPresent([String: PrimitiveValue].self, forKey: key) ?? [:]
        }
        app = try map(.app)
        essentials = try map(.essentials)
        gamepad = try map(.gamepad)
        html = try map(.html)
        others = try map(.others)
        renpy = try map(.renpy)
        rpg = try map(.rpg)
        ruffle = try map(.ruffle)
        theme = try c.decodeIfPresent(ThemeConfig.self, forKey: .theme)
    }

    /// Devuelve estos ajustes con los valores de `other` por encima.
    func overridden(by other: Settings) -> Settings {
        func merge(_ path: KeyPath<Settings, [String: PrimitiveValue]>) -> [String: PrimitiveValue] {
            self[keyPath: path].merging(other[keyPath: path]) { _, new in new }
        }
        var result = self
        result.app = merge(\.app)
        result.essentials = merge(\.essentials)
        result.gamepad = merge(\.gamepad)
        result.html = merge(\.html)
        result.others = merge(\.others)
        result.renpy = merge(\.renpy)
        result.rpg = merge(\.rpg)
        result.ruffle = merge(\.ruffle)
        result.theme = other.theme ?? theme
        return result
    }

    /// Valores por defecto de `SettingsFactory.loadDefault()`. Los códigos de tecla son de Android.
    static func defaults() -> Settings {
        var s = Settings()
        s.app = [
            "cheats": .bool(true),
            "defFolder": .string(Paths.gamesRoot.path),
            "followsystemtheme": .bool(false),
            "language": .string("en"),
            "scopedstorage": .bool(false),
            "lockscreen": .bool(false),
            "experimental": .bool(false),
            "contentFilter": .bool(false),
        ]
        s.essentials = [
            "pokefix": .bool(true),
            "inorifix": .bool(true),
            "pokeinput": .bool(false),
            "disableautotiles": .bool(true),
        ]
        s.gamepad = [
            "xKeyCode": .int(54), "yKeyCode": .int(113), "zKeyCode": .int(45),
            "aKeyCode": .int(52), "bKeyCode": .int(59), "cKeyCode": .int(46),
            "lKeyCode": .int(66), "rKeyCode": .int(111),
            "clKeyCode": .int(132), "crKeyCode": .int(138),
            "xKeyCode1": .int(32), "yKeyCode1": .int(31), "zKeyCode1": .int(50),
            "aKeyCode1": .int(51), "bKeyCode1": .int(29), "cKeyCode1": .int(47),
            "lKeyCode1": .int(66), "rKeyCode1": .int(111),
            "clKeyCode1": .int(132), "crKeyCode1": .int(138),
            "btnOpacity": .int(50), "btnScale": .int(100),
        ]
        s.html = [
            "uselocalsaves": .bool(true),
            "webgl": .bool(true),
            "useServer": .bool(false),
            "desktopMode": .bool(false),
        ]
        s.renpy = [
            "cheats": .bool(true),
            "renpy_autosave": .bool(false),
            "renpy_hw_video": .bool(true),
            "renpy_phonesmallvariant": .bool(false),
        ]
        s.rpg = [
            "cheats": .bool(true),
            "useRuby18": .bool(true),
            "copyText": .bool(false),
            "debug": .bool(false),
            "smoothScaling": .bool(true),
            "vsync": .bool(false),
            "frameSkip": .bool(false),
            "solidFonts": .bool(false),
            "pathCache": .bool(false),
            "prebuiltPathCache": .bool(true),
            "customFont": .string(""),
            "windowSize": .string("640x480"),
            "speedUp": .string("1"),
            "fontScale": .string("0.75"),
            "usePIXI6": .bool(false),
            "animateAutotiles": .bool(false),
        ]
        s.ruffle = [
            "backend": .string("opengl"),
            "quality": .string("high"),
            "scaleMode": .string("showall"),
            "letterbox": .string("on"),
            "loadBehavior": .string("streaming"),
        ]
        return s
    }
}
