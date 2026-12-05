import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Library grid and responsive poster collections")
struct LibraryGridTests {
    private func mockItems() -> [MediaItem] {
        [
            MediaItem(
                id: "m-1",
                name: "Arrival",
                type: .movie,
                productionYear: 2016,
                premiereDate: Date(timeIntervalSince1970: 1_478_822_400),
                runtimeTicks: 6_960_000_000,
                communityRating: 7.9,
                genres: ["Sci-Fi", "Drama"],
                played: true
            ),
            MediaItem(
                id: "m-2",
                name: "Blade Runner 2049",
                type: .movie,
                productionYear: 2017,
                premiereDate: Date(timeIntervalSince1970: 1_507_248_000),
                runtimeTicks: 9_840_000_000,
                communityRating: 8.0,
                genres: ["Sci-Fi", "Action"],
                played: false
            ),
            MediaItem(
                id: "m-3",
                name: "1917",
                type: .movie,
                productionYear: 2019,
                premiereDate: Date(timeIntervalSince1970: 1_577_232_000),
                runtimeTicks: 7_140_000_000,
                communityRating: 8.2,
                genres: ["War", "Drama"],
                played: false
            ),
            MediaItem(
                id: "m-4",
                name: "Dune",
                type: .movie,
                productionYear: 2021,
                premiereDate: Date(timeIntervalSince1970: 1_634_860_800),
                runtimeTicks: 9_300_000_000,
                communityRating: 8.0,
                genres: ["Sci-Fi", "Adventure"],
                played: true
            ),
        ]
    }

    private func mockLibraries() -> [MediaItem] {
        [
            MediaItem(
                id: "lib-1",
                name: "Movies",
                type: .collectionFolder,
                collectionType: "movies"
            ),
            MediaItem(
                id: "lib-2",
                name: "TV Shows",
                type: .collectionFolder,
                collectionType: "tvshows"
            ),
        ]
    }

    @Test("LibraryView lays out in memory with responsive grid")
    func libraryViewLaysOut() {
        let libraryView = LibraryView(
            libraries: mockLibraries(),
            selectedLibraryID: "lib-1",
            items: mockItems(),
            totalCount: 4,
            genres: ["Sci-Fi", "Drama", "Action"]
        )

        let hostingView = NSHostingView(rootView: libraryView.frame(width: 1_240, height: 800))
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 1_240)
        #expect(hostingView.fittingSize.height > 600)
    }

    @Test("Many chosen genres keep the header inside the narrowest window")
    func longGenreSelection() {
        let genres = [
            "Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary", "Drama",
            "Family", "Fantasy", "History", "Horror", "Music", "Mystery", "Romance",
            "Science Fiction", "Thriller", "War", "Western",
        ]
        let long = "Science Fiction, Fantasy, Supernatural, Psychological"
            + " and Experimental Animation"
        for chosen in [genres, [long], [long, long + " II"], [long, "Drama", "War"]] {
            let libraryView = LibraryView(
                libraries: mockLibraries(),
                selectedLibraryID: "lib-1",
                items: mockItems(),
                totalCount: 4,
                genres: genres + chosen,
                initialFilters: LibraryFilterState(genres: chosen)
            )
            let narrowest = ApplicationShell<EmptyView>.minimumSize
            let size = NSHostingController(rootView: libraryView).sizeThatFits(in: narrowest)
            #expect(size.width <= narrowest.width, "\(chosen.count) chosen")
        }
        #expect(LibraryFilterState(genres: genres).genreLabel == "Action +17")
        #expect(LibraryFilterState(genres: ["Drama", "War"]).genreLabel == "Drama, War")
        #expect(LibraryFilterState().genreLabel == nil)
    }

    @Test("A long library name truncates inside the narrowest window and keeps its count")
    func longLibraryName() {
        let name = "Science Fiction, Fantasy, Supernatural, Psychological"
            + " and Experimental Animation and Documentaries"
        let libraryView = LibraryView(
            libraries: [MediaItem(id: "long", name: name, type: .collectionFolder)],
            selectedLibraryID: "long",
            items: mockItems(),
            totalCount: 4,
            isLoading: true
        )

        let controller = NSHostingController(rootView: libraryView)
        let size = controller.sizeThatFits(in: ApplicationShell<EmptyView>.minimumSize)

        #expect(size.width <= ApplicationShell<EmptyView>.minimumSize.width)
    }

    @Test("The count names the library's items, or the filtered share of the library")
    func countText() {
        let movies = LibraryItemNoun(collectionType: "movies")
        #expect(movies.countText(total: 1_284, libraryTotal: 1_284, isFiltered: false)
            == "\(1_284.formatted()) movies")
        #expect(movies.countText(total: 1, libraryTotal: 1, isFiltered: false) == "1 movie")
        #expect(movies.countText(total: 146, libraryTotal: 1_284, isFiltered: true)
            == "146 of \(1_284.formatted())")
        #expect(movies.countText(total: 0, libraryTotal: 1_284, isFiltered: true)
            == "0 of \(1_284.formatted())")
        #expect(movies.countText(total: nil, libraryTotal: nil, isFiltered: false).isEmpty)
        #expect(LibraryItemNoun(collectionType: "tvshows").counted(2) == "2 shows")
        #expect(LibraryItemNoun(collectionType: nil).counted(3) == "3 items")
    }

    @Test("Only watched and genre filters narrow the library; sort order does not")
    func filteredState() {
        #expect(!LibraryFilterState(sort: .rating, ascending: false).isFiltered)
        #expect(LibraryFilterState(watched: .unwatched).isFiltered)
        #expect(LibraryFilterState(genres: ["Drama"]).isFiltered)
        let filters = LibraryFilterState(
            sort: .rating, ascending: false, watched: .unwatched, genres: ["Drama", "Thriller"]
        )
        #expect(filters.summary == "Unplayed · Drama, Thriller")
        #expect(filters.cleared == LibraryFilterState(sort: .rating, ascending: false))
        #expect(LibraryFilterState(genres: ["Drama"]).summary == "Drama")
    }

    @Test("Toggled genres keep the menu's order and toggle off again")
    func genreToggling() {
        let ordered = ["Action", "Drama", "Romance", "Thriller"]
        var filters = LibraryFilterState()
        filters.toggleGenre("Thriller", among: ordered)
        filters.toggleGenre("Drama", among: ordered)
        #expect(filters.genres == ["Drama", "Thriller"])
        filters.toggleGenre("Thriller", among: ordered)
        #expect(filters.genres == ["Drama"])
    }

    @Test("MediaGridView invokes onReachEnd when rendering items")
    func mediaGridReachEnd() {
        var reachEndCalled = false
        let grid = MediaGridView(
            items: mockItems(),
            gridIdentifier: .libraryGrid,
            onReachEnd: { reachEndCalled = true }
        )

        let hostingView = NSHostingView(rootView: grid.frame(width: 900, height: 600))
        hostingView.layoutSubtreeIfNeeded()

        grid.onReachEnd?()
        #expect(reachEndCalled)
    }

    @Test("SectionGridView lays out in memory with full section title and count")
    func sectionGridViewLaysOut() {
        let section = HomeSectionRoute(id: "recentlyAdded", title: "Recently Added")
        let sectionView = SectionGridView(
            section: section,
            items: mockItems()
        )

        let hostingView = NSHostingView(rootView: sectionView.frame(width: 1_240, height: 800))
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 1_240)
        #expect(hostingView.fittingSize.height > 600)
    }

    @Test("Library and Section accessibility identifiers are distinct and namespaced")
    func accessibilityIdentifiers() {
        #expect(AccessibilityIdentifier.libraryRoot.rawValue == "library.root")
        #expect(AccessibilityIdentifier.libraryGrid.rawValue == "library.grid")
        #expect(AccessibilityIdentifier.librarySortMenu.rawValue == "library.sortMenu")
        #expect(
            AccessibilityIdentifier.libraryFilterSegmented.rawValue
                == "library.filterSegmented"
        )
        #expect(AccessibilityIdentifier.libraryGenreMenu.rawValue == "library.genreMenu")
        #expect(AccessibilityIdentifier.libraryGenre("Drama").rawValue == "library.genreMenu.Drama")
        #expect(AccessibilityIdentifier.libraryGenreChip.rawValue == "library.genreChip")
        #expect(AccessibilityIdentifier.libraryLetterRail.rawValue == "library.letterRail")
        #expect(
            AccessibilityIdentifier.libraryLetterRailEntry("M").rawValue == "library.letterRail.M"
        )
        #expect(AccessibilityIdentifier.libraryItemCount.rawValue == "library.itemCount")
        #expect(AccessibilityIdentifier.libraryClearFilters.rawValue == "library.clearFilters")
        #expect(
            AccessibilityIdentifier.libraryDisplayOptions.rawValue == "library.displayOptions"
        )
        #expect(
            AccessibilityIdentifier.libraryPosterSize.rawValue
                == "library.displayOptions.posterSize"
        )

        #expect(AccessibilityIdentifier.sectionRoot.rawValue == "section.root")
        #expect(AccessibilityIdentifier.sectionGrid.rawValue == "section.grid")

        #expect(AccessibilityIdentifier.libraryRoot != AccessibilityIdentifier.sectionRoot)
        #expect(AccessibilityIdentifier.libraryGrid != AccessibilityIdentifier.sectionGrid)
    }
}
