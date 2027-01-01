import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    private enum Picker { case files, folder }

    @EnvironmentObject private var appState: AppState
    @State private var search = ""
    @State private var picker = Picker.files
    @State private var isPicking = false
    @State private var selected: Game?

    private var games: [Game] {
        let found = search.isEmpty ? appState.games : appState.games.filter { $0.title.localizedStandardContains(search) }
        return appState.settings.librarySort.sort(found)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                    ForEach(games) { game in
                        GameCard(game: game, showDetails: { selected = game })
                    }
                }
                .padding()
            }
            .overlay { emptyState }
            .searchable(text: $search, prompt: "Buscar juegos")
            .refreshable { appState.addNewFolders() }
            .navigationTitle("JoiPlay")
            .navigationDestination(item: $selected) { GameDetailView(gameID: $0.id) }
            .toolbar {
                Menu("Ordenar", systemImage: "arrow.up.arrow.down") {
                    SwiftUI.Picker("Ordenar", selection: $appState.settings.librarySort) {
                        ForEach(LibrarySort.allCases) { Text($0.title).tag($0) }
                    }
                }
                Menu("Añadir", systemImage: "plus") {
                    Button("Archivo", systemImage: "doc.zipper") { pick(.files) }
                    Button("Carpeta", systemImage: "folder") { pick(.folder) }
                    Button("Buscar en la carpeta JoiPlay", systemImage: "arrow.clockwise") { scan() }
                }
            }
            .fileImporter(
                isPresented: $isPicking,
                allowedContentTypes: picker == .folder ? [.folder] : [.archive, .data],
                allowsMultipleSelection: picker == .files
            ) { result in
                appState.report { appState.importItems(try result.get()) }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if appState.games.isEmpty {
            ContentUnavailableView {
                Label("Aún no hay juegos", systemImage: "gamecontroller")
            } description: {
                Text("Añade un juego en ZIP, 7z, RAR, APK, JGP, SWF o PCK, o copia su carpeta en JoiPlay/games con la app Archivos.")
            } actions: {
                Button("Añadir un archivo") { pick(.files) }.buttonStyle(.borderedProminent)
                Button("Añadir una carpeta") { pick(.folder) }
            }
        } else if games.isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }

    private func pick(_ kind: Picker) {
        picker = kind
        isPicking = true
    }

    private func scan() {
        let count = appState.addNewFolders()
        appState.message = .init(
            title: "Carpeta JoiPlay",
            text: count == 0 ? "No hay juegos nuevos en JoiPlay/games." : "Juegos añadidos: \(count).")
    }
}

private struct GameCard: View {
    @EnvironmentObject private var appState: AppState
    let game: Game
    let showDetails: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { appState.launch(game) } label: {
                GameCover(game: game)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Jugar a \(game.title)")
            .contextMenu {
                Button("Jugar", systemImage: "play.fill") { appState.launch(game) }
                Button("Ajustes y herramientas", systemImage: "slider.horizontal.3", action: showDetails)
            }
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text([game.typeName, game.version].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button("Ajustes de \(game.title)", systemImage: "ellipsis.circle", action: showDetails)
                    .labelStyle(.iconOnly)
                    .font(.title3)
            }
        }
    }
}

/// Portada reducida al tamaño de la tarjeta: muchas son capturas a pantalla completa.
struct GameCover: View {
    let game: Game
    @State private var image: UIImage?

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "gamecontroller.fill").font(.largeTitle).foregroundStyle(.tertiary)
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
            .task(id: game.iconURL) {
                guard let url = game.iconURL else { return }
                image = await Task.detached { Self.thumbnail(of: url) }.value
            }
    }

    private nonisolated static func thumbnail(of url: URL) -> UIImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 700,
        ] as [CFString: Any] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image)
    }
}

extension Game {
    var typeName: String {
        switch type {
        case "renpy", "renpy7", "renpy8": return "Ren'Py"
        case "rpgmmv": return "RPG Maker MV"
        case "rpgmmz": return "RPG Maker MZ"
        case "rpgmxp": return "RPG Maker XP"
        case "rpgmvx": return "RPG Maker VX"
        case "rpgmvxace": return "RPG Maker VX Ace"
        case "mkxp-z": return "RPG Maker (mkxp)"
        case "godot", "godot3", "godot4": return "Godot"
        case "html": return "HTML"
        default: return type.capitalized
        }
    }
}
