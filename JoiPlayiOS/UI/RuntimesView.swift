import SwiftUI

struct RuntimesView: View {
    var body: some View {
        NavigationStack {
            List {
                section("Disponibles", BuiltInPlugins.all.filter(\.available))
                section("Todavía no", BuiltInPlugins.all.filter { !$0.available })
            }
            .navigationTitle("Motores")
        }
    }

    @ViewBuilder private func section(_ title: String, _ plugins: [RuntimePluginInfo]) -> some View {
        if !plugins.isEmpty {
            Section(title) {
                ForEach(plugins) { plugin in
                    LabeledContent {
                        Text(plugin.version)
                    } label: {
                        Text(plugin.name)
                        Text(plugin.types.joined(separator: ", "))
                    }
                }
            }
        }
    }
}
