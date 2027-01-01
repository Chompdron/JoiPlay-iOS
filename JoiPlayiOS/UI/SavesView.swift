import RenPlayCore
import SwiftUI

struct SavesView: View {
    @EnvironmentObject private var appState: AppState
    let game: Game
    @State private var saves: [SaveSlot]?
    @State private var backups: [BackupEntry] = []
    @State private var isImporting = false
    @State private var shared: SharedFile?

    private let manager = SaveManager()

    var body: some View {
        List {
            Section {
                ForEach(saves ?? []) { save in
                    Button { appState.launch(game, saveSlot: save.renpySlotName) } label: { SaveRow(save: save) }
                        .buttonStyle(.plain)
                        .disabled(save.renpySlotName == nil)
                }
                .onDelete(perform: delete)
            } footer: {
                if saves?.isEmpty == false { Text("Toca una partida para abrir el juego en ese punto.") }
            }
            if !backups.isEmpty {
                Section {
                    ForEach(backups) { backup in
                        Button("Restaurar la copia del \(backup.createdAt.formatted(date: .abbreviated, time: .shortened))") {
                            importSaves(backup.url)
                        }
                    }
                } header: {
                    Text("Copias automáticas")
                } footer: {
                    Text("JoiPlay guarda las tres últimas al abrir el juego. Restaurar sustituye las partidas que se llamen igual.")
                }
            }
        }
        .overlay {
            if saves?.isEmpty == true && backups.isEmpty {
                ContentUnavailableView("No hay partidas guardadas", systemImage: "externaldrive",
                                       description: Text("Puedes importar las de tu ordenador o de Android."))
            }
        }
        .navigationTitle("Partidas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Partidas", systemImage: "ellipsis.circle") {
                Button("Importar partidas", systemImage: "square.and.arrow.down") { isImporting = true }
                Button("Exportar todas", systemImage: "square.and.arrow.up", action: export)
                    .disabled(saves?.isEmpty != false)
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.data, .archive], allowsMultipleSelection: true) { result in
            appState.report { for url in try result.get() { importSaves(url) } }
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .task { await reload() }
    }

    private func reload() async {
        let folder = game.savesURL
        // Cada partida es un zip del que hay que sacar la captura.
        saves = await Task.detached { SaveManager().listSaves(in: folder) }.value
        backups = manager.listBackups(in: appState.backupsURL(for: game))
    }

    private func delete(_ offsets: IndexSet) {
        appState.report {
            for index in offsets {
                guard let save = saves?[index] else { continue }
                try FileManager.default.removeItem(at: game.savesURL.appendingPathComponent(save.filename))
            }
        }
        saves?.remove(atOffsets: offsets)
    }

    private func importSaves(_ url: URL) {
        appState.report {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let count = try manager.importSaves(from: url, into: game.savesURL, backupDir: appState.backupsURL(for: game))
            appState.message = .init(title: "Partidas", text: "Archivos importados: \(count).")
        }
        Task { await reload() }
    }

    private func export() {
        appState.report {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(game.id) - partidas.zip")
            try manager.exportSavesZip(from: game.savesURL, to: url)
            shared = SharedFile(url: url)
        }
    }
}

private struct SaveRow: View {
    let save: SaveSlot

    private var title: String {
        switch save.kind {
        case .persistent: return "Progreso general"
        case .auto: return "Automática \(save.slotLabel.replacingOccurrences(of: "Auto ", with: ""))"
        case .quick: return "Rápida \(save.slotLabel.replacingOccurrences(of: "Quick ", with: ""))"
        default: return "Partida \(save.slotLabel)"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let data = save.screenshotData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "doc").foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 54)
            .background(.quaternary)
            .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                if let info = save.extraInfo, !info.isEmpty { Text(info).font(.caption).lineLimit(1) }
                Text(save.modifiedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
