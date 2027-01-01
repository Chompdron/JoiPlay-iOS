import SwiftUI

/// Motores con ajustes propios.
enum EngineSettings: String, CaseIterable, Identifiable {
    case renpy = "Ren'Py", rpgMaker = "RPG Maker", godot = "Godot", flash = "Flash"

    var id: String { rawValue }

    init?(game: Game) {
        if game.isRenPy { self = .renpy }
        else if game.isRPGMaker { self = .rpgMaker }
        else if game.isGodot { self = .godot }
        else if game.isFlash { self = .flash }
        else { return nil }
    }

    /// - game: `nil` en los ajustes generales.
    @MainActor @ViewBuilder func sections(settings: Binding<Settings>, game: Game? = nil) -> some View {
        switch self {
        case .renpy: RenPySettingsSections(settings: settings, game: game)
        case .rpgMaker: RPGMakerSettingsSections(settings: settings)
        case .godot: GodotSettingsSections(settings: settings)
        case .flash: FlashSettingsSections(settings: settings)
        }
    }
}

extension Binding where Value == Settings {
    typealias Map = WritableKeyPath<Settings, [String: PrimitiveValue]>

    func flag(_ map: Map, _ key: String, default fallback: Bool = false) -> Binding<Bool> {
        Binding<Bool> { wrappedValue[keyPath: map][key]?.boolValue ?? fallback } set: { wrappedValue[keyPath: map][key] = .bool($0) }
    }

    func text(_ map: Map, _ key: String, default fallback: String = "") -> Binding<String> {
        Binding<String> { wrappedValue[keyPath: map][key]?.stringValue ?? fallback } set: { wrappedValue[keyPath: map][key] = .string($0) }
    }
}

struct SettingToggle: View {
    let title: String
    var detail = ""
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
            if !detail.isEmpty { Text(detail) }
        }
    }
}

private struct RPGMakerSettingsSections: View {
    @Binding var settings: Settings

    var body: some View {
        Section {
            Picker("Pantalla", selection: $settings.text(\.others, RGSSConfiguration.orientationKey, default: GameOrientation.any.rawValue)) {
                ForEach(GameOrientation.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Picker("Ruby", selection: $settings.text(\.others, RGSSConfiguration.rubyKey)) {
                Text("Automático").tag("")
                Text("1.8 (XP y VX)").tag("18")
                Text("1.9 (VX Ace)").tag("19")
                Text("3.1").tag("31")
            }
            SettingToggle(title: "Trucos", detail: "Añade el menú de trucos al del juego.", isOn: $settings.flag(\.rpg, "cheats"))
            SettingToggle(title: "Suavizar la imagen", detail: "Si está desactivado, los píxeles se ven nítidos.",
                          isOn: $settings.flag(\.rpg, "smoothScaling"))
            SettingToggle(title: "Saltar fotogramas", detail: "Para juegos que van lentos.", isOn: $settings.flag(\.rpg, "frameSkip"))
            SettingToggle(title: "Sincronización vertical", detail: "Evita cortes en la imagen.", isOn: $settings.flag(\.rpg, "vsync"))
            SettingToggle(title: "Modo de prueba", detail: "Como al probar el juego desde RPG Maker, con su menú de depuración.",
                          isOn: $settings.flag(\.rpg, "debug"))
            SettingToggle(title: "Permitir conexión a internet", isOn: $settings.flag(\.others, RGSSConfiguration.networkKey))
            SettingToggle(title: "Teclado del propio juego", detail: "En los de Pokémon Essentials, para escribir nombres sin el teclado de iOS.",
                          isOn: $settings.flag(\.others, RGSSConfiguration.inGameKeyboardKey))
        } header: {
            Text("RPG Maker XP, VX y VX Ace")
        } footer: {
            Text("Si un juego usa los recursos comunes de RPG Maker (RTP), copia su carpeta en JoiPlay/RTP con la app Archivos, con el nombre RPGXP, RPGVX o RPGVXACE.")
        }
    }
}

private struct GodotSettingsSections: View {
    @Binding var settings: Settings

    var body: some View {
        Section("Godot") {
            Picker("Pantalla", selection: $settings.text(\.others, GodotRuntime.orientationKey)) {
                Text("La del juego").tag("")
                ForEach(GameOrientation.allCases) { Text($0.title).tag($0.rawValue) }
            }
            SettingToggle(title: "Gráficos compatibles", detail: "Para juegos que van lentos o se ven mal. Pierden algunos efectos.",
                          isOn: $settings.flag(\.others, GodotRuntime.compatibilityKey))
        }
    }
}

private struct FlashSettingsSections: View {
    @Binding var settings: Settings

    var body: some View {
        Section("Flash") {
            Picker("Calidad", selection: $settings.text(\.ruffle, "quality", default: "high")) {
                Text("Baja").tag("low")
                Text("Media").tag("medium")
                Text("Alta").tag("high")
                Text("Máxima").tag("best")
            }
            Picker("Tamaño", selection: $settings.text(\.ruffle, "scaleMode", default: "showall")) {
                Text("Entero").tag("showall")
                Text("Llenar y recortar").tag("noborder")
                Text("Estirar").tag("exactfit")
                Text("Original").tag("noscale")
            }
            SettingToggle(title: "Tapar lo que sobresale", detail: "Con franjas negras a los lados del juego.", isOn: Binding {
                settings.ruffle["letterbox"]?.stringValue != "off"
            } set: {
                settings.ruffle["letterbox"] = .string($0 ? "on" : "off")
            })
        }
    }
}
