import XCTest
@testable import JoiPlayiOS

final class EngineDetectorTests: TemporaryFolderTestCase {
    private func detect(_ files: [String]) throws -> String {
        let game = UUID().uuidString
        for file in files { try write("\(game)/\(file)") }
        return EngineDetector.detect(folder: folder.appendingPathComponent(game))
    }

    func testDetectsEachEngine() throws {
        let cases: [(String, [String])] = [
            ("rpgmmz", ["js/rmmz_core.js", "index.html"]),
            ("rpgmmv", ["www/js/rpg_core.js"]),
            ("rpgmvxace", ["Game.exe", "zz.txt", "Game.RGSS3A"]),
            ("rpgmvx", ["Data/System.rvdata"]),
            ("rpgmxp", ["a.txt", "b.txt", "Game.rgssad"]),
            ("tyrano", ["tyrano/libs.js"]),
            ("kirikiri2", ["data.xp3"]),
            ("flash", ["juego.swf"]),
            ("renpy", ["renpy/main.py", "game/script.rpyc"]),
            ("renpy", ["game/archive.rpa"]),
            ("unity", ["Juego.exe", "Juego_Data/data.txt"]),
            ("godot", ["leeme.txt", "juego.pck"]),
            ("electron", ["resources/app.asar"]),
            ("html", ["index.html"]),
        ]
        for (expected, files) in cases { XCTAssertEqual(try detect(files), expected, "\(files)") }
    }

    func testTwineIsFoundInAnyPage() throws {
        try write("t/historia.html", #"<tw-storydata name="x" creator="Twine">"#)
        XCTAssertEqual(EngineDetector.detect(folder: folder.appendingPathComponent("t")), "twine")
    }
}
