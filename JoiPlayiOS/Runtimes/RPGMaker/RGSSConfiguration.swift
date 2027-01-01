import Foundation

/// Lo que necesita mkxp-z para abrir un juego de RPG Maker XP, VX o VX Ace con los ajustes de JoiPlay.
struct RGSSConfiguration {
    /// Intérprete de los scripts del juego.
    struct Ruby: Equatable {
        /// "18", "19" o "31".
        var version: String
        /// Ruby 3.1 también entiende los scripts antiguos, pero hay que avisarle.
        var isLegacy: Bool
    }

    static let rubyKey = "rgss_ruby"
    static let orientationKey = "rgss_orientation"
    static let networkKey = "rgss_network"
    static let inGameKeyboardKey = "rgss_ingame_keyboard"
    /// Carpetas de `JoiPlay/RTP`, las mismas que en Android.
    static let rtpFolders = ["rpgmxp": "RPGXP", "rpgmvx": "RPGVX", "rpgmvxace": "RPGVXACE", "mkxp-z": "mkxp-z"]

    let game: Game
    let settings: Settings
    var rtpRoot = Paths.rtp
    var userPatches = Paths.userPatches

    var orientation: GameOrientation {
        settings.others[Self.orientationKey].flatMap { GameOrientation(rawValue: $0.stringValue) } ?? .any
    }

    /// El elegido a mano; si no, el de la biblioteca que trae el juego, y si no trae ninguna, el que
    /// usaba RPG Maker.
    var ruby: Ruby {
        let chosen = settings.others[Self.rubyKey]?.stringValue ?? ""
        if ["18", "19", "31"].contains(chosen) { return Ruby(version: chosen, isLegacy: game.type != "mkxp-z") }
        if let bundled = bundledRuby { return bundled }
        switch game.type {
        case "mkxp-z": return Ruby(version: "31", isLegacy: false)
        case "rpgmvxace": return Ruby(version: "19", isLegacy: true)
        default: return Ruby(version: settings.rpg["useRuby18"]?.boolValue == false ? "19" : "18", isLegacy: true)
        }
    }

    /// Los juegos adaptados a mkxp traen su intérprete: `x64-msvcrt-ruby310.dll`, `msvcrt-ruby18.dll`…
    private var bundledRuby: Ruby? {
        for name in names(in: game.folderURL).map({ $0.lowercased() }) where name.hasSuffix(".dll") {
            guard let match = name.firstMatch(of: #/msvcrt-ruby(\d)(\d)/#) else { continue }
            switch (match.1, match.2) {
            case ("1", "8"): return Ruby(version: "18", isLegacy: true)
            case ("1", _): return Ruby(version: "19", isLegacy: true)
            default: return Ruby(version: "31", isLegacy: false)
            }
        }
        return nil
    }

    /// RTP que pide `Game.ini` y que no está en `JoiPlay/RTP`. El juego puede funcionar sin él si trae
    /// todos sus archivos.
    var missingRTP: String? {
        guard rtps.isEmpty, game.type != "mkxp-z" else { return nil }
        guard let ini = names(in: game.folderURL).first(where: { $0.lowercased() == "game.ini" }),
              let data = try? Data(contentsOf: game.folderURL.appendingPathComponent(ini)) else { return nil }
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            guard let match = line.firstMatch(of: #/^\s*RTP\d?\s*=\s*(.+?)\s*$/#.ignoresCase()) else { continue }
            return String(match.1)
        }
        return nil
    }

    /// Carpetas con los recursos comunes de RPG Maker. En Android están dentro de `app`.
    private var rtps: [String] {
        guard let expected = Self.rtpFolders[game.type],
              let name = names(in: rtpRoot).first(where: { $0.lowercased() == expected.lowercased() }) else { return [] }
        let folder = rtpRoot.appendingPathComponent(name, isDirectory: true)
        guard !names(in: folder).isEmpty else { return [] }
        let inner = folder.appendingPathComponent("app", isDirectory: true)
        return [(names(in: inner).isEmpty ? folder : inner).path]
    }

    /// Ajustes que se ponen por encima del `mkxp.json` del juego.
    var overlay: [String: Any] {
        let rpg = settings.rpg
        func flag(_ key: String) -> Bool { rpg[key]?.boolValue == true }
        let own = ownConfiguration
        var overlay: [String: Any] = [
            "smoothScaling": flag("smoothScaling") ? 1 : 0,
            "smoothScalingDown": flag("smoothScaling") ? 1 : 0,
            "vsync": flag("vsync"),
            "frameSkip": flag("frameSkip"),
            "pathCache": true,
        ]
        // El de Android es 0,75 para todos los juegos: aquí el motor calcula el que toca.
        if let text = rpg["fontScale"]?.stringValue, let scale = Double(text), scale > 0, scale != 0.75 {
            overlay["fontScale"] = scale
        }
        // mkxp-z cambia el tamaño de la imagen en vez de adaptarla a la ventana.
        for key in ["defScreenW", "defScreenH"] where own[key] != nil { overlay[key] = 0 }
        if !rtps.isEmpty { overlay["RTP"] = (own["RTP"] as? [String] ?? []) + rtps }

        let fm = FileManager.default
        func existing(_ urls: [URL]) -> [String] { urls.map(\.path).filter(fm.fileExists(atPath:)) }
        func add(_ key: String, _ urls: [URL]) {
            let paths = existing(urls)
            if !paths.isEmpty { overlay[key] = (own[key] as? [String] ?? []) + paths }
        }
        add("patches", [game.folderURL.appendingPathComponent("patch")])
        add("preloadScript", [game.folderURL.appendingPathComponent("preload.rb")])
        add("postloadScript", [game.folderURL.appendingPathComponent("postload.rb")])
        add("scriptPatches", [userPatches, game.folderURL.appendingPathComponent("patches.json")])
        return overlay
    }

    private var ownConfiguration: [String: Any] {
        let data = try? Data(contentsOf: game.folderURL.appendingPathComponent("mkxp.json"))
        return data.flatMap { try? JSONSerialization.jsonObject(with: $0, options: .json5Allowed) } as? [String: Any] ?? [:]
    }

    private func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }
}
