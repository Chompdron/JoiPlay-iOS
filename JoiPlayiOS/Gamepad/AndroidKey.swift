import Foundation

/// Los ajustes de JoiPlay guardan códigos de tecla de Android (`KeyEvent.KEYCODE_*`). Aquí se
/// traducen a los de JavaScript, para juegos web, y a los de SDL, para Ren'Py.
struct AndroidKey: Equatable {
    static let up = 19
    static let down = 20
    static let left = 21
    static let right = 22
    static let enter = 66
    static let backspace = 67
    static let home = 122

    let name: String
    let jsKey: String
    let jsCode: String
    let jsKeyCode: Int
    let sdlKeycode: Int32
    let sdlScancode: Int32

    /// Sin `sdl`, la tecla no produce ningún carácter y SDL usa su scancode con el bit 30 activo.
    private init(_ name: String, _ jsKey: String, _ jsCode: String, _ jsKeyCode: Int,
                 sdl: Int? = nil, scancode: Int) {
        self.name = name
        self.jsKey = jsKey
        self.jsCode = jsCode
        self.jsKeyCode = jsKeyCode
        sdlKeycode = Int32(sdl ?? (scancode | 1 << 30))
        sdlScancode = Int32(scancode)
    }

    init?(code: Int) {
        switch code {
        case 7...16: // 0–9
            let n = code - 7
            self.init("\(n)", "\(n)", "Digit\(n)", 48 + n, sdl: 48 + n, scancode: n == 0 ? 39 : 29 + n)
        case 29...54: // A–Z
            let n = code - 29
            let letter = String(UnicodeScalar(UInt8(65 + n)))
            self.init(letter, letter.lowercased(), "Key\(letter)", 65 + n, sdl: 97 + n, scancode: 4 + n)
        case 131...142: // F1–F12
            let n = code - 130
            self.init("F\(n)", "F\(n)", "F\(n)", 111 + n, scancode: 57 + n)
        default:
            guard let key = Self.special[code] else { return nil }
            self = key
        }
    }

    /// Tecla que escribe ese carácter sin acentos ni símbolos.
    static func code(for character: Character) -> Int? {
        guard let value = character.lowercased().unicodeScalars.first?.value, character.unicodeScalars.count == 1 else { return nil }
        switch value {
        case 97...122: return Int(value) - 97 + 29
        case 48...57: return Int(value) - 48 + 7
        case 32: return 62
        default: return nil
        }
    }

    /// Teclas que se pueden asignar a un botón del mando.
    static let assignable: [Int] = [66, 62, 111, 113, 59, 57, 61, 67, 92, 93, 122, 123, up, down, left, right]
        + Array(29...54) + Array(7...16) + Array(131...142)

    private static let special: [Int: AndroidKey] = [
        4: .init("Atrás", "Escape", "Escape", 27, sdl: 27, scancode: 41),
        up: .init("Arriba", "ArrowUp", "ArrowUp", 38, scancode: 82),
        down: .init("Abajo", "ArrowDown", "ArrowDown", 40, scancode: 81),
        left: .init("Izquierda", "ArrowLeft", "ArrowLeft", 37, scancode: 80),
        right: .init("Derecha", "ArrowRight", "ArrowRight", 39, scancode: 79),
        57: .init("Alt", "Alt", "AltLeft", 18, scancode: 226),
        58: .init("Alt derecha", "Alt", "AltRight", 18, scancode: 230),
        59: .init("Mayús", "Shift", "ShiftLeft", 16, scancode: 225),
        60: .init("Mayús derecha", "Shift", "ShiftRight", 16, scancode: 229),
        61: .init("Tabulador", "Tab", "Tab", 9, sdl: 9, scancode: 43),
        62: .init("Espacio", " ", "Space", 32, sdl: 32, scancode: 44),
        enter: .init("Intro", "Enter", "Enter", 13, sdl: 13, scancode: 40),
        backspace: .init("Retroceso", "Backspace", "Backspace", 8, sdl: 8, scancode: 42),
        92: .init("Re Pág", "PageUp", "PageUp", 33, scancode: 75),
        93: .init("Av Pág", "PageDown", "PageDown", 34, scancode: 78),
        111: .init("Esc", "Escape", "Escape", 27, sdl: 27, scancode: 41),
        112: .init("Supr", "Delete", "Delete", 46, sdl: 127, scancode: 76),
        113: .init("Ctrl", "Control", "ControlLeft", 17, scancode: 224),
        114: .init("Ctrl derecha", "Control", "ControlRight", 17, scancode: 228),
        home: .init("Inicio", "Home", "Home", 36, scancode: 74),
        123: .init("Fin", "End", "End", 35, scancode: 77),
    ]
}
