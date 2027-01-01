import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var cacheSize: Int64 = 0

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(EngineSettings.allCases) { engine in
                        NavigationLink(engine.rawValue) {
                            Form { engine.sections(settings: $appState.settings) }
                                .navigationTitle(engine.rawValue)
                                .navigationBarTitleDisplayMode(.inline)
                        }
                    }
                } header: {
                    Text("Juegos")
                } footer: {
                    Text("Cada juego puede tener los suyos, desde su ficha.")
                }
                GamepadSettingsSections(settings: $appState.settings)
                Section {
                    Picker("Cerrar por inactividad", selection: $appState.settings.screenTimeout) {
                        ForEach(Settings.screenTimeouts, id: \.self) { minutes in
                            Text(minutes == 0 ? "Nunca" : "\(minutes) minutos").tag(minutes)
                        }
                    }
                } footer: {
                    Text("Cierra el juego si pasa ese tiempo sin usarse. En los de Ren'Py hace antes un guardado rápido.")
                }
                Section {
                    LabeledContent("Parches", value: hasUserPatches ? "Los tuyos" : "Los de JoiPlay")
                } footer: {
                    Text("Para usar tus propios parches de Ren'Py, guarda un patches.json en la carpeta JoiPlay de la app Archivos.")
                }
                Section {
                    LabeledContent("Motores descomprimidos", value: cacheSize.formatted(.byteCount(style: .file)))
                    Button("Liberar este espacio", role: .destructive, action: clearEngines).disabled(cacheSize == 0)
                } footer: {
                    Text("Se vuelven a preparar al abrir un juego.")
                }
                Section("Acerca de") {
                    LabeledContent("Versión", value: version)
                    NavigationLink("Licencia (GPL 3.0)") { DocumentView(title: "Licencia", url: Bundle.main.url(forResource: "LICENSE", withExtension: nil)) }
                    NavigationLink("Componentes de terceros") { LicensesView() }
                }
            }
            .navigationTitle("Ajustes")
            .task { cacheSize = await Self.size(of: Paths.engines) }
        }
    }

    private var hasUserPatches: Bool { FileManager.default.fileExists(atPath: Paths.userPatches.path) }

    private func clearEngines() {
        appState.report {
            try FileManager.default.removeItem(at: Paths.engines)
            try Paths.bootstrap()
            cacheSize = 0
        }
    }

    private static func size(of folder: URL) async -> Int64 {
        await Task.detached {
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
            var total: Int64 = 0
            while let url = files?.nextObject() as? URL {
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            return total
        }.value
    }
}
