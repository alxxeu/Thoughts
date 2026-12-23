import AppKit
import Foundation
import Testing
@testable import Thoughts

@MainActor
struct SpaceToolbarSettingsTests {
    private func makeDefaults() -> UserDefaults {
        let name = "toolbar-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func hidingPersistsAndResets() {
        let defaults = makeDefaults()
        let settings = SpaceToolbarSettings(defaults: defaults)
        #expect(settings.hidden.isEmpty)
        settings.setHidden(.lockSpace, true)
        settings.setHidden(.plugins, true)
        #expect(SpaceToolbarSettings(defaults: defaults).hidden == [.lockSpace, .plugins])
        settings.setHidden(.lockSpace, false)
        #expect(SpaceToolbarSettings(defaults: defaults).hidden == [.plugins])
        settings.reset()
        #expect(SpaceToolbarSettings(defaults: defaults).hidden.isEmpty)
    }

    @Test func everythingCanBeHidden() {
        let settings = SpaceToolbarSettings(defaults: makeDefaults())
        ToolbarItem.allCases.forEach { settings.setHidden($0, true) }
        #expect(settings.hidden.count == ToolbarItem.allCases.count)
    }

    @Test func unknownStoredItemsAreIgnored() {
        let defaults = makeDefaults()
        // askAI — иконка из версий до 1.7.
        defaults.set(["askAI", "lockSpace"], forKey: "spaceToolbar.hiddenItems")
        #expect(SpaceToolbarSettings(defaults: defaults).hidden == [.lockSpace])
    }

    @Test func orderDefaultsSwapsAndPersists() {
        let defaults = makeDefaults()
        let settings = SpaceToolbarSettings(defaults: defaults)
        #expect(settings.order == ToolbarItem.allCases)
        settings.move(.clearSpace, to: 0, within: [.lockSpace, .tidyCards, .clearSpace])
        #expect(SpaceToolbarSettings(defaults: defaults).order == [.clearSpace, .lockSpace, .tidyCards, .plugins])
        settings.move(.clearSpace, to: 2, within: [.clearSpace, .lockSpace, .tidyCards])
        #expect(settings.order == [.lockSpace, .tidyCards, .clearSpace, .plugins])
        settings.reset()
        #expect(SpaceToolbarSettings(defaults: defaults).order == ToolbarItem.allCases)
    }

    @Test func storedOrderIgnoresUnknownAndAppendsNew() {
        let defaults = makeDefaults()
        defaults.set(["trashOld", "clearSpace", "askAI", "clearSpace"], forKey: "spaceToolbar.order")
        #expect(SpaceToolbarSettings(defaults: defaults).order == [.clearSpace, .tidyCards, .lockSpace, .plugins])
    }
}

@MainActor
struct BackgroundChoiceTests {
    @Test func idsResolve() {
        #expect(BackgroundChoice.resolve("builtin.material") == .material)
        #expect(BackgroundChoice.resolve("image") == .image)
        #expect(BackgroundChoice.resolve("custom:#102030") == .color(FullScreenBackgroundOption.resolve("custom:#102030")))
        #expect(BackgroundChoice.resolve("builtin.sand") == .color(FullScreenBackgroundOption.resolve("builtin.sand")))
        #expect(BackgroundChoice.resolve("garbage") == .material)
    }

    @Test @MainActor func presetsAdaptToTheAppearance() throws {
        let graphite = FullScreenBackgroundOption.resolve("builtin.graphite").color
        let dark = try #require(NSAppearance(named: .darkAqua))
        let light = try #require(NSAppearance(named: .aqua))
        var darkHex = "", lightHex = ""
        dark.performAsCurrentDrawingAppearance { darkHex = graphite.hexString }
        light.performAsCurrentDrawingAppearance { lightHex = graphite.hexString }
        #expect(darkHex == "#1E1E20")
        #expect(lightHex == "#E7E7EA")
    }
}
