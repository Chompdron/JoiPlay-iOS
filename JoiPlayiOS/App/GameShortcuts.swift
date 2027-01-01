import AppIntents

/// Acción de la app Atajos que abre un juego. Un atajo se puede poner en la pantalla de inicio, que
/// es lo más parecido en iOS a los accesos directos de Android.
struct PlayGameIntent: AppIntent {
    static let title: LocalizedStringResource = "Jugar"
    static let description = IntentDescription("Abre un juego de JoiPlay.")
    static let openAppWhenRun = true

    @Parameter(title: "Juego")
    var game: GameEntity

    static var parameterSummary: some ParameterSummary { Summary("Jugar a \(\.$game)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppState.shared.launch(id: game.id)
        return .result()
    }
}

struct GameEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Juego"
    static let defaultQuery = GameQuery()

    let id: String
    let title: String
    let icon: URL?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", image: icon.map { DisplayRepresentation.Image(url: $0) })
    }
}

struct GameQuery: EntityStringQuery {
    func suggestedEntities() async throws -> [GameEntity] {
        try GameMapStore.load().map { GameEntity(id: $0.id, title: $0.title, icon: $0.iconURL) }
    }

    func entities(for identifiers: [String]) async throws -> [GameEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func entities(matching text: String) async throws -> [GameEntity] {
        try await suggestedEntities().filter { $0.title.localizedStandardContains(text) }
    }
}

struct GameShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayGameIntent(), phrases: ["Jugar con \(.applicationName)"],
                    shortTitle: "Jugar", systemImageName: "gamecontroller.fill")
    }
}
