import RenPlayCore
import SwiftUI

/// Ajustes de un juego. Mientras no tenga los suyos, usa los generales.
struct GameSettingsView: View {
    @EnvironmentObject private var appState: AppState
    let game: Game
    @State private var settings = Settings()
    @State private var isCustom = false

    var body: some View {
        Form {
            Section {
                Toggle("Ajustes propios para este juego", isOn: $isCustom)
            } footer: {
                Text("Si está desactivado, se usan los de la pestaña Ajustes.")
            }
            Group {
                if game.isRenPy { RenPySettingsSections(settings: $settings, game: game) }
                GamepadSettingsSections(settings: $settings)
            }
            .disabled(!isCustom)
        }
        .navigationTitle("Ajustes del juego")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isCustom = SettingsStore.loadGame(game) != nil
            settings = SettingsStore.effective(for: game, global: appState.settings)
        }
        .onChange(of: isCustom) {
            appState.report { try SettingsStore.saveGame(isCustom ? settings : nil, for: game) }
            if !isCustom { settings = appState.settings }
        }
        .onChange(of: settings) {
            if isCustom { appState.report { try SettingsStore.saveGame(settings, for: game) } }
        }
    }
}

struct RenPySettingsSections: View {
    @EnvironmentObject private var appState: AppState
    @Binding var settings: Settings
    /// Sin juego son los ajustes generales: el motor se elige para cada juego.
    var game: Game?

    var body: some View {
        Section {
            if let game { enginePicker(game) }
            Picker("Pantalla", selection: orientation) {
                ForEach(RenPyOrientation.allCases) { Text($0.title).tag($0) }
            }
            ForEach(RenPyOption.android) { OptionToggle(option: $0, settings: $settings) }
        } header: {
            Text("Ren'Py")
        }
        Section("Ren'Py en iOS") {
            ForEach(RenPyOption.iOS) { OptionToggle(option: $0, settings: $settings) }
        }
    }

    private func enginePicker(_ game: Game) -> some View {
        let catalog = appState.renpy.catalog
        let automatic = catalog.engine(for: game.folderURL, preferred: nil)?.version ?? "ninguno"
        let selection = Binding<String> {
            settings.renpy[RenPyEnvironment.engineKey]?.stringValue ?? ""
        } set: {
            settings.renpy[RenPyEnvironment.engineKey] = $0.isEmpty ? nil : .string($0)
        }
        return Picker("Motor", selection: selection) {
            Text("Automático (\(automatic))").tag("")
            ForEach(catalog.engines) { Text($0.version).tag($0.version) }
        }
    }

    private var orientation: Binding<RenPyOrientation> {
        Binding { RenPyOrientation(settings: settings) } set: {
            settings.renpy[RenPyOrientation.key] = .string($0.rawValue)
        }
    }
}

private struct OptionToggle: View {
    let option: RenPyOption
    @Binding var settings: Settings

    var body: some View {
        Toggle(isOn: Binding { option.isOn(in: settings) } set: { settings.renpy[option.key] = .bool($0) }) {
            Text(option.title)
            if !option.detail.isEmpty { Text(option.detail) }
        }
    }
}

struct GamepadSettingsSections: View {
    @Binding var settings: Settings

    private static let buttons = ["x", "y", "z", "a", "b", "c", "l", "r"]

    var body: some View {
        Section {
            Toggle("Ocultar al empezar", isOn: flag("hideGamepad", default: false))
            Toggle("Permitir diagonales", isOn: flag("diagonalMovement", default: true))
            Toggle("Vibrar al pulsar", isOn: flag("hapticFeedback", default: false))
            slider("Opacidad", key: "btnOpacity", default: 50, range: 10...100)
            slider("Tamaño", key: "btnScale", default: 100, range: 50...200)
            DisclosureGroup("Teclas") {
                ForEach(Self.buttons, id: \.self) { button in
                    Picker("Botón \(button.uppercased())", selection: keyCode("\(button)KeyCode")) {
                        ForEach(AndroidKey.assignable, id: \.self) { code in
                            Text(AndroidKey(code: code)?.name ?? "\(code)").tag(code)
                        }
                    }
                }
            }
        } header: {
            Text("Mando en pantalla")
        } footer: {
            Text("En los juegos de Ren'Py empieza oculto: se muestra desde el panel del juego.")
        }
    }

    private func flag(_ key: String, default fallback: Bool) -> Binding<Bool> {
        Binding { settings.gamepad[key]?.boolValue ?? fallback } set: { settings.gamepad[key] = .bool($0) }
    }

    private func keyCode(_ key: String) -> Binding<Int> {
        Binding { settings.gamepad[key]?.intValue ?? 0 } set: { settings.gamepad[key] = .int($0) }
    }

    private func slider(_ title: String, key: String, default fallback: Int, range: ClosedRange<Double>) -> some View {
        let value = Binding<Double> {
            Double(settings.gamepad[key]?.intValue ?? fallback)
        } set: {
            settings.gamepad[key] = .int(Int($0))
        }
        return LabeledContent("\(title): \(Int(value.wrappedValue)) %") {
            Slider(value: value, in: range, step: 5) { Text(title) }
        }
    }
}
