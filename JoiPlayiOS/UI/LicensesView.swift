import SwiftUI

/// Avisos de los componentes que lleva la app. Los de cada motor van dentro de su carpeta.
struct LicensesView: View {
    private struct Component: Decodable, Identifiable {
        let name: String
        let license: String
        let text: String

        var id: String { name }
    }

    @State private var rpgMaker: [Component] = []

    var body: some View {
        List {
            NavigationLink("Resumen") { DocumentView(title: "Resumen", url: Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "md")) }
            Section {
                ForEach(GodotEngine.all, id: \.name) { engine in
                    notice("Godot \(engine.version)", engine: engine.name)
                }
                notice("PurismCore (Live2D)", engine: "PurismCore6")
                NavigationLink("Ruffle") { DocumentView(title: "Ruffle", url: RuffleRuntime.folder?.appendingPathComponent("LICENSE_MIT")) }
            }
            Section("Motor de RPG Maker") {
                // Sus términos piden este texto, con el mismo tamaño que los demás y con el enlace.
                Link("mkxp-z-apple-mobile, Copyright (C) 2026 Mateo M., https://github.com/mateo-m/mkxp-z-apple-mobile",
                     destination: URL(string: "https://github.com/mateo-m/mkxp-z-apple-mobile")!)
                ForEach(rpgMaker) { component in
                    NavigationLink { DocumentView(title: component.name, text: component.text) } label: {
                        Text(component.name)
                        Text(component.license)
                    }
                }
            }
        }
        .navigationTitle("Componentes de terceros")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let file = folder(of: "RGSS")?.appendingPathComponent("licenses.json")
            rpgMaker = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Component].self, from: $0) } ?? []
        }
    }

    private func notice(_ title: String, engine: String) -> some View {
        NavigationLink(title) { DocumentView(title: title, url: folder(of: engine)?.appendingPathComponent("COPYRIGHT.txt")) }
    }

    private func folder(of engine: String) -> URL? { NativeEngine.url(of: engine)?.deletingLastPathComponent() }
}

struct DocumentView: View {
    let title: String
    var url: URL?
    var text: String?

    var body: some View {
        ScrollView {
            Text(text ?? url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
                .font(.footnote)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
