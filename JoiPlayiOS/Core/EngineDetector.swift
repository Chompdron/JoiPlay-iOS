import Foundation
import RenPlayCore

/// Réplica de `f4.a.b(folder)`: detecta el motor por los archivos de la carpeta del juego.
/// El orden importa. Las extensiones solo se buscan en el primer nivel, como en Android.
enum EngineDetector {
    static func detect(folder: URL) -> String {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        let lowered = names.map { $0.lowercased() }

        func exists(_ paths: String...) -> Bool {
            paths.contains { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }
        }
        func hasExtension(_ ext: String) -> Bool {
            lowered.contains { $0.hasSuffix("." + ext) }
        }

        if exists("js/rmmz_core.js") { return "rpgmmz" }
        if exists("www/js/rpg_core.js", "js/rpg_core.js") { return "rpgmmv" }
        if exists("Data/System.rvdata2") || hasExtension("rgss3a") { return "rpgmvxace" }
        if exists("Data/System.rvdata") || hasExtension("rgss2a") { return "rpgmvx" }
        if lowered.contains(where: { $0.hasPrefix("x64-msvcrt-ruby") }) { return "mkxp-z" }
        if exists("Data/System.rxdata") || hasExtension("rgssad") { return "rpgmxp" }
        if exists("tyrano") { return "tyrano" }
        if exists("package.nw") { return "construct" }
        if exists("root.pfs") { return "artemis" }
        if hasExtension("xp3") || exists("data/KAGLayer.tjs", "data/startup.tjs") { return "kirikiri2" }
        if exists("0.txt", "00.txt", "00.ns2", "arc.sar", "arc.nsa", "nscr_sec.dat", "nscript.___",
                  "nscript.dat", "pscript.dat") { return "nscripter" }
        if names.contains(where: { isTwine(folder.appendingPathComponent($0)) }) { return "twine" }
        if hasExtension("swf") { return "flash" }
        // Android solo mira renpy/ y game/. Los juegos sacados de un APK no traen renpy/.
        if exists("renpy") && exists("game") || LibraryStore.isValidRenPyGame(at: folder) { return "renpy" }
        if exists("UnityPlayer.dll") || names.contains(where: {
            $0.lowercased().hasSuffix(".exe") && exists(($0 as NSString).deletingPathExtension + "_Data")
        }) { return "unity" }
        if exists("love.dll") { return "love" }
        if hasExtension("win") { return "gamemaker" }
        if hasExtension("wolf") { return "wolfrpg" }
        if exists("libpanda.dll") { return "panda3d" }
        if hasExtension("rpf") { return "rage" }
        if hasExtension("grp") { return "buildengine" }
        // También encuentra el paquete que va dentro del ejecutable, que Android no mira.
        if let pack = GodotPack.find(in: folder) { return pack.major >= 4 ? "godot4" : "godot3" }
        if hasExtension("pck") { return "godot" }
        if exists("gdx.dll", "gdx64.dll") { return "libgdx" }
        if exists("live.dll") { return "livemaker" }
        if exists("resources/app.asar", "resources/app") { return "electron" }
        return "html"
    }

    private static func isTwine(_ file: URL) -> Bool {
        guard file.pathExtension.lowercased() == "html",
              let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 50_000_000,
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return data.range(of: Data(#"creator="Twine""#.utf8)) != nil
            || data.range(of: Data("twine-position".utf8)) != nil
    }
}
