import XCTest
@testable import JoiPlayiOS

final class StorageTests: TemporaryFolderTestCase {
    func testReadsAndroidPrimitiveValues() throws {
        let json = #"{"a":{"int":54,"string":null,"boolean":null},"b":{"int":null,"string":"en","boolean":null},"c":{"int":null,"string":null,"boolean":true},"d":{"int":null,"string":null,"boolean":null}}"#
        let values = try JSONDecoder().decode([String: PrimitiveValue].self, from: Data(json.utf8))
        XCTAssertEqual(values, ["a": .int(54), "b": .string("en"), "c": .bool(true), "d": .null])
    }

    func testReadsValuesFromTheFirstIOSVersion() throws {
        let values = try JSONDecoder().decode([String: PrimitiveValue].self, from: Data(#"{"a":1,"b":"x","c":true,"d":null}"#.utf8))
        XCTAssertEqual(values, ["a": .int(1), "b": .string("x"), "c": .bool(true), "d": .null])
    }

    func testWritesTheThreeKeysAndroidRequires() throws {
        let data = try JSONEncoder().encode(["a": PrimitiveValue.bool(false)])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        XCTAssertEqual(Set(object["a"]!.keys), ["int", "string", "boolean"])
        XCTAssertEqual(object["a"]!["boolean"] as? Bool, false)
        XCTAssertTrue(object["a"]!["int"] is NSNull)
    }

    func testSettingsIgnoreUnknownKeysAndFillMissingMaps() throws {
        let json = #"{"renpy":{"cheats":{"int":null,"string":null,"boolean":false}},"future":1,"theme":null}"#
        let settings = Settings.defaults().overridden(by: try JSONDecoder().decode(Settings.self, from: Data(json.utf8)))
        XCTAssertEqual(settings.renpy["cheats"], .bool(false))
        XCTAssertEqual(settings.gamepad["clKeyCode"], .int(132))
    }

    func testGameMapUsesAndroidShape() throws {
        let game = Game(title: "Demo", id: "demo", folder: "/sdcard/demo", type: "renpy")
        let data = try GameMapStore.encode([game])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        XCTAssertEqual(Array(object["map"]!.keys), ["demo"])
        XCTAssertEqual(try GameMapStore.decode(data), [game])
    }

    func testLibrarySort() {
        func game(_ title: String, _ date: Int64?, _ count: Int?) -> Game {
            var game = Game(title: title, id: title, folder: "/x", type: "renpy")
            game.date = date
            game.playCount = count
            return game
        }
        let games = [game("Cielo 10", 1, 5), game("bosque", nil, nil), game("Cielo 2", 3, 5)]
        XCTAssertEqual(LibrarySort.title.sort(games).map(\.title), ["bosque", "Cielo 2", "Cielo 10"])
        XCTAssertEqual(LibrarySort.newest.sort(games).map(\.title), ["Cielo 2", "Cielo 10", "bosque"])
        XCTAssertEqual(LibrarySort.mostPlayed.sort(games).map(\.title), ["Cielo 2", "Cielo 10", "bosque"])

        var settings = Settings.defaults()
        XCTAssertEqual(settings.librarySort, .title)
        settings.librarySort = .mostPlayed
        XCTAssertEqual(settings.librarySort, .mostPlayed)
    }

    func testGameMapReadsTheFirstIOSVersion() throws {
        let json = #"{"demo":{"title":"Demo","id":"demo","folder":"/x","type":"html"}}"#
        XCTAssertEqual(try GameMapStore.decode(Data(json.utf8)).map(\.id), ["demo"])
    }

    func testFoldersFollowTheAppContainer() throws {
        let old = "/var/mobile/Containers/Data/Application/OLD/Documents/JoiPlay/games/demo"
        XCTAssertEqual(Paths.relocated(old), Paths.gamesRoot.appendingPathComponent("demo").path)
        XCTAssertEqual(Paths.relocated("/sdcard/otro"), "/sdcard/otro")
    }

    func testGameSettingsOverrideGlobalOnes() throws {
        let game = Game(title: "Demo", id: "demo", folder: folder.path, type: "renpy")
        var global = Settings.defaults()
        global.renpy["renpy_autosave"] = .bool(true)
        XCTAssertEqual(SettingsStore.effective(for: game, global: global).renpy["renpy_autosave"], .bool(true))

        var own = Settings()
        own.renpy["renpy_autosave"] = .bool(false)
        try SettingsStore.saveGame(own, for: game)
        XCTAssertEqual(SettingsStore.effective(for: game, global: global).renpy["renpy_autosave"], .bool(false))

        try SettingsStore.saveGame(nil, for: game)
        XCTAssertNil(SettingsStore.loadGame(game))
    }

    func testReadsConfigurationFromTheAndroidPlugin() throws {
        try write("configuration.json", #"{"cheats":false,"renpy_less_memory":true,"other":true}"#)
        let game = Game(title: "Demo", id: "demo", folder: folder.path, type: "renpy")
        XCTAssertEqual(SettingsStore.loadGame(game)?.renpy, ["cheats": .bool(false), "renpy_less_memory": .bool(true)])
    }
}
