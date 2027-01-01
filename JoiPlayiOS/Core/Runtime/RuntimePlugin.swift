import Foundation

/// Equivalente al meta-data de los APK-plugin (`cyou.joiplay.runtime.types`, `...version`).
struct RuntimePluginInfo: Identifiable, Hashable {
    var id: String { package }
    var name: String
    var package: String
    var types: [String]
    var version: String
    var available: Bool
}

enum BuiltInPlugins {
    /// Los 6 plugins APK de JoiPlay 1.21 + el runtime Web.
    static let all: [RuntimePluginInfo] = renpy + [
        .init(name: "HTML/Web", package: "cyou.joiplay.joiplay", types: WebRuntime.types, version: "1.0.0", available: true),
        .init(name: "RPG Maker", package: "cyou.joiplay.runtime.rpgmaker", types: ["rpgmxp", "rpgmvx", "rpgmvxace", "mkxp-z"], version: "1.00.00", available: false),
        .init(name: "Ruffle", package: "cyou.joiplay.runtime.ruffle", types: ["ruffle", "flash"], version: "10000", available: false),
        .init(name: "Godot 4", package: "cyou.joiplay.runtime.godot4", types: ["godot4"], version: "4.4.1", available: false),
        .init(name: "Godot 3", package: "cyou.joiplay.runtime.godot3", types: ["godot3"], version: "3.6", available: false),
    ]

    /// En iOS hay varios motores de cada rama: se listan los que trae esta compilación.
    private static var renpy: [RuntimePluginInfo] {
        [(8, "cyou.joiplay.runtime.renpy.v8d4d1"), (7, "cyou.joiplay.runtime.renpy.v7d7d1")].map { major, package in
            let versions = RenPyEngineCatalog.bundled.engines.map(\.version).filter { $0.hasPrefix("\(major).") }
            return .init(name: "Ren'Py \(major)", package: package, types: ["renpy", "renpy\(major)"],
                         version: versions.joined(separator: ", "), available: !versions.isEmpty)
        }
    }
}
