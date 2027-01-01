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
        .init(name: "RPG Maker", package: "cyou.joiplay.runtime.rpgmaker", types: RPGMakerRuntime.types, version: "mkxp-z",
              available: NativeEngine.url(of: "RGSS") != nil),
        .init(name: "Ruffle", package: "cyou.joiplay.runtime.ruffle", types: RuffleRuntime.types, version: RuffleRuntime.version,
              available: RuffleRuntime.folder != nil),
        godot(4, package: "cyou.joiplay.runtime.godot4"),
        godot(3, package: "cyou.joiplay.runtime.godot3"),
    ]

    private static func godot(_ major: Int, package: String) -> RuntimePluginInfo {
        let versions = GodotEngine.all.filter { $0.major == major && NativeEngine.url(of: $0.name) != nil }.map(\.version)
        return .init(name: "Godot \(major)", package: package, types: ["godot\(major)"],
                     version: versions.joined(separator: ", "), available: !versions.isEmpty)
    }

    /// En iOS hay varios motores de cada rama: se listan los que trae esta compilación.
    private static var renpy: [RuntimePluginInfo] {
        [(8, "cyou.joiplay.runtime.renpy.v8d4d1"), (7, "cyou.joiplay.runtime.renpy.v7d7d1")].map { major, package in
            let versions = RenPyEngineCatalog.bundled.engines.map(\.version).filter { $0.hasPrefix("\(major).") }
            return .init(name: "Ren'Py \(major)", package: package, types: ["renpy", "renpy\(major)"],
                         version: versions.joined(separator: ", "), available: !versions.isEmpty)
        }
    }
}
