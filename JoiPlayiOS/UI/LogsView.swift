import RenPlayCore
import SwiftUI

/// Registros de los motores nativos. En Ren'Py, la sesión (`renplay_session.log`), `log.txt` y, si ha
/// fallado, `traceback.txt`.
struct LogsView: View {
    @EnvironmentObject private var appState: AppState
    let game: Game
    @State private var files: [URL] = []

    var body: some View {
        List(files, id: \.self) { file in
            NavigationLink(file.lastPathComponent) { LogView(file: file) }
        }
        .overlay {
            if files.isEmpty {
                ContentUnavailableView("Todavía no hay registros", systemImage: "doc.text",
                                       description: Text("Se crean al abrir el juego."))
            }
        }
        .navigationTitle("Registros")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let found = (try? FileManager.default.contentsOfDirectory(at: game.logsURL, includingPropertiesForKeys: nil)) ?? []
            files = found.filter { ["txt", "log"].contains($0.pathExtension) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
    }
}

private struct LogView: View {
    @EnvironmentObject private var appState: AppState
    let file: URL
    @State private var text = ""
    @State private var shared: SharedFile?

    var body: some View {
        ScrollView {
            Text(text)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(file.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Compartir", systemImage: "square.and.arrow.up", action: share).disabled(text.isEmpty)
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .onAppear {
            let raw = (try? Data(contentsOf: file)).map { String(decoding: $0.suffix(200_000), as: UTF8.self) } ?? ""
            // Las rutas del iPhone no aportan nada a quien lea el registro.
            text = DiagnosticScrubber.scrub(
                raw, containerRoot: Paths.documents.deletingLastPathComponent().path, bundlePath: Bundle.main.bundlePath)
        }
    }

    private func share() {
        appState.report {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.lastPathComponent)
            try text.write(to: url, atomically: true, encoding: .utf8)
            shared = SharedFile(url: url)
        }
    }
}
