import Foundation
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Library display options")
struct LibraryDisplayOptionsTests {
    private func defaults(_ name: String) -> UserDefaults {
        let suiteName = "LightWeaver.LibraryDisplayOptionsTests.\(name)"
        let suite = UserDefaults(suiteName: suiteName) ?? .standard
        suite.removePersistentDomain(forName: suiteName)
        return suite
    }

    @Test("A library nobody changed shows medium posters with titles and watched badges")
    func defaultsForUnknownLibrary() {
        let store = LibraryDisplayOptionsStore(defaults: defaults("unknown"))
        #expect(store.options(for: "movies") == LibraryDisplayOptions())
        #expect(store.options(for: "movies").posterSize == .medium)
        #expect(store.options(for: nil).showsTitles)
    }

    @Test("Options are remembered per library and survive a new store")
    func perLibraryPersistence() {
        let suite = defaults("persistence")
        let store = LibraryDisplayOptionsStore(defaults: suite)
        store.update("movies") {
            $0.posterSize = .large
            $0.showsWatchedBadge = false
        }
        store.update("shows") { $0.showsTitles = false }

        let reloaded = LibraryDisplayOptionsStore(defaults: suite)
        #expect(reloaded.options(for: "movies").posterSize == .large)
        #expect(!reloaded.options(for: "movies").showsWatchedBadge)
        #expect(reloaded.options(for: "movies").showsTitles)
        #expect(!reloaded.options(for: "shows").showsTitles)
        #expect(reloaded.options(for: "shows").posterSize == .medium)
    }

    @Test("Without a library there is nothing to remember")
    func noLibrary() {
        let suite = defaults("noLibrary")
        let store = LibraryDisplayOptionsStore(defaults: suite)
        store.update(nil) { $0.posterSize = .small }
        #expect(store.optionsByLibrary.isEmpty)
    }

    @Test("The slider's four stops grow the poster's minimum width")
    func posterSizes() {
        let widths = LibraryPosterSize.allCases.map(\.minimumWidth)
        #expect(widths == widths.sorted())
        #expect(LibraryPosterSize.allCases.count == 4)
        #expect(LibraryPosterSize.medium.minimumWidth == 150)
        #expect(LibraryPosterSize.large.minimumWidth == 206)
    }
}
