import AppIntents
import PhotosUI
import SwiftUI

struct GameDetailView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let gameID: String
    @State private var isRenaming = false
    @State private var isDeleting = false
    @State private var isUnpacking = false
    @State private var isPatching = false
    @State private var title = ""
    @State private var cover: PhotosPickerItem?

    private var game: Game? { appState.games.first { $0.id == gameID } }

    var body: some View {
        if let game { content(game) }
    }

    private func content(_ game: Game) -> some View {
        List {
            Section {
                GameCover(game: game)
                    .frame(maxWidth: 360)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                Button { appState.launch(game) } label: {
                    Label("Jugar", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section {
                NavigationLink { GameSettingsView(game: game) } label: {
                    Label("Ajustes del juego", systemImage: "slider.horizontal.3")
                }
                if game.isRenPy {
                    NavigationLink { SavesView(game: game) } label: {
                        Label("Partidas guardadas", systemImage: "externaldrive")
                    }
                }
                if game.hasLogs {
                    NavigationLink { LogsView(game: game) } label: {
                        Label("Registros", systemImage: "doc.text")
                    }
                }
            }
            tools(game)
            Section {
                LabeledContent("Tipo", value: game.typeName)
                if let version = game.version { LabeledContent("Versión", value: version) }
                if game.isRenPy { RenPyEngineInfo(game: game) }
                LabeledContent("Veces abierto", value: "\(game.playCount ?? 0)")
                LabeledContent("Carpeta", value: "JoiPlay/games/\(game.folderURL.lastPathComponent)")
                if let folder = URL(string: "shareddocuments://" + game.folderURL.path(percentEncoded: true)) {
                    Button("Abrir la carpeta en Archivos", systemImage: "folder") { openURL(folder) }
                }
            } header: {
                Text("Información")
            } footer: {
                Text("Si Archivos no entra en la carpeta a la primera, vuelve aquí y pulsa otra vez.")
            }
            Section {
                ShortcutsLink()
            } footer: {
                Text("En la app Atajos, usa la acción «Jugar» con este juego y añádela a la pantalla de inicio.")
            }
            Section {
                Button("Exportar el juego", systemImage: "square.and.arrow.up") { appState.export(game) }
            } footer: {
                Text("Crea un .jgp con el juego y tus partidas, para abrirlo con JoiPlay en otro dispositivo. Necesita tanto espacio libre como ocupa el juego.")
            }
            Section {
                Button("Cambiar el nombre", systemImage: "pencil") {
                    title = game.title
                    isRenaming = true
                }
                PhotosPicker(selection: $cover, matching: .images) {
                    Label("Cambiar la portada", systemImage: "photo")
                }
                Button("Eliminar el juego", systemImage: "trash", role: .destructive) { isDeleting = true }
            }
        }
        .navigationTitle(game.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $appState.exported, onDismiss: GameExporter.clean) { ShareSheet(url: $0.url) }
        .onChange(of: cover) {
            guard let item = cover else { return }
            cover = nil
            Task {
                guard let image = try? await item.loadTransferable(type: Data.self) else { return }
                appState.setCover(image, for: game)
            }
        }
        .alert("Cambiar el nombre", isPresented: $isRenaming) {
            TextField("Nombre", text: $title)
            Button("Guardar") { appState.rename(game, to: title) }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("¿Eliminar \(game.title)?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                appState.delete(game)
                dismiss()
            }
        } message: {
            Text(game.isRenPy
                ? "Se borran los archivos del juego. JoiPlay conserva una copia de las partidas por si lo vuelves a añadir."
                : "Se borran los archivos del juego y sus partidas.")
        }
    }

    private func tools(_ game: Game) -> some View {
        Section {
            Button("Añadir un parche, traducción o mod", systemImage: "puzzlepiece.extension") { isPatching = true }
                .fileImporter(isPresented: $isPatching, allowedContentTypes: [.archive, .data, .folder],
                              allowsMultipleSelection: true) { result in
                    appState.report { appState.installPatches(try result.get(), into: game) }
                }
            if game.isRenPy {
                Button("Desempaquetar archivos .rpa", systemImage: "shippingbox") { isUnpacking = true }
                    .disabled(RenPyArchives.archives(in: game).isEmpty)
                    .confirmationDialog("Desempaquetar", isPresented: $isUnpacking, titleVisibility: .visible) {
                        Button("Conservar los .rpa") { appState.unpack(game, deletingArchives: false) }
                        Button("Borrar los .rpa al terminar", role: .destructive) { appState.unpack(game, deletingArchives: true) }
                    } message: {
                        Text("Necesita tanto espacio libre como ocupan los .rpa. Solo se borran si se ha extraído todo.")
                    }
                Button("Descompilar scripts", systemImage: "chevron.left.forwardslash.chevron.right") {
                    appState.confirmDecompile(game)
                }
            }
        } header: {
            Text("Herramientas")
        } footer: {
            Text("Los archivos del parche sustituyen a los del juego que se llamen igual."
                + (game.isRenPy ? " Desempaquetar y descompilar sirven para traducirlo o modificarlo." : ""))
        }
    }
}

private struct RenPyEngineInfo: View {
    @EnvironmentObject private var appState: AppState
    let game: Game

    var body: some View {
        let settings = SettingsStore.effective(for: game, global: appState.settings)
        let preferred = settings.renpy[RenPyEnvironment.engineKey]?.stringValue
        let engine = appState.renpy.catalog.engine(for: game.folderURL, preferred: preferred)
        LabeledContent("Motor", value: engine.map { "Ren'Py \($0.version)" } ?? "Ninguno")
    }
}
