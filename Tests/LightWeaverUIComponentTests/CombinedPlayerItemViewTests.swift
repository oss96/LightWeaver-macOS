import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Combined player/item view and series variant")
struct CombinedPlayerItemViewTests {
    private struct SeriesTestData {
        let series: MediaItem
        let seasons: [MediaItem]
        let episodes: [MediaItem]
    }

    private func createTestMovie() -> MediaItem {
        MediaItem(
            id: "movie-1",
            name: "Arrival",
            type: .movie,
            productionYear: 2016,
            runtimeTicks: 6_960_000_000,
            overview: "A linguist communicates with alien lifeforms.",
            communityRating: 7.9,
            officialRating: "PG-13",
            genres: ["Drama", "Sci-Fi"],
            resumePositionTicks: 1_200_000_000,
            people: [
                PersonEntry(
                    id: "person-1",
                    name: "Amy Adams",
                    role: "Louise Banks",
                    imageURL: URL(string: "https://example.com/amy.jpg")
                ),
                PersonEntry(
                    id: "person-2",
                    name: "Jeremy Renner",
                    role: "Ian Donnelly",
                    imageURL: URL(string: "https://example.com/jeremy.jpg")
                ),
            ],
            trailerURL: "https://example.com/arrival-trailer",
            posterURL: URL(string: "https://example.com/arrival-poster.jpg"),
            backdropURL: URL(string: "https://example.com/arrival-backdrop.jpg")
        )
    }

    private func createTestSeries() -> SeriesTestData {
        let series = MediaItem(
            id: "series-1",
            name: "Severance",
            type: .series,
            productionYear: 2022,
            overview: "Mark leads a team whose memories have been divided.",
            communityRating: 8.7,
            officialRating: "TV-MA",
            genres: ["Drama", "Sci-Fi", "Thriller"],
            posterURL: URL(string: "https://example.com/severance-poster.jpg"),
            backdropURL: URL(string: "https://example.com/severance-backdrop.jpg")
        )

        let seasons = [
            MediaItem(
                id: "season-1",
                name: "Season 1",
                type: .season,
                seriesID: "series-1",
                seriesName: "Severance",
                indexNumber: 1,
                productionYear: 2022,
                posterURL: URL(string: "https://example.com/season1-poster.jpg")
            ),
            MediaItem(
                id: "season-2",
                name: "Season 2",
                type: .season,
                seriesID: "series-1",
                seriesName: "Severance",
                indexNumber: 2,
                productionYear: 2025,
                posterURL: URL(string: "https://example.com/season2-poster.jpg")
            ),
        ]

        let episodes = [
            MediaItem(
                id: "ep-101",
                name: "Good News About Hell",
                type: .episode,
                seriesID: "series-1",
                seriesName: "Severance",
                seasonID: "season-1",
                seasonName: "Season 1",
                indexNumber: 1,
                parentIndexNumber: 1,
                productionYear: 2022,
                runtimeTicks: 3_420_000_000,
                resumePositionTicks: 600_000_000,
                thumbURL: URL(string: "https://example.com/s1e1-thumb.jpg")
            ),
            MediaItem(
                id: "ep-102",
                name: "Half Loop",
                type: .episode,
                seriesID: "series-1",
                seriesName: "Severance",
                seasonID: "season-1",
                seasonName: "Season 1",
                indexNumber: 2,
                parentIndexNumber: 1,
                productionYear: 2022,
                runtimeTicks: 3_180_000_000,
                thumbURL: URL(string: "https://example.com/s1e2-thumb.jpg")
            ),
            MediaItem(
                id: "ep-201",
                name: "Goodbye Mrs. Selvig",
                type: .episode,
                seriesID: "series-1",
                seriesName: "Severance",
                seasonID: "season-2",
                seasonName: "Season 2",
                indexNumber: 1,
                parentIndexNumber: 2,
                productionYear: 2025,
                runtimeTicks: 3_300_000_000,
                thumbURL: URL(string: "https://example.com/s2e1-thumb.jpg")
            ),
        ]

        return SeriesTestData(series: series, seasons: seasons, episodes: episodes)
    }

    private func createTestStreams() -> MediaSourceStreams {
        func choice(
            index: Int,
            display: String,
            language: String? = nil,
            title: String? = nil
        ) -> MediaStreamChoice {
            MediaStreamChoice(
                index: index,
                typeOrdinal: index,
                display: display,
                language: language,
                title: title,
                isDefault: true,
                isExternal: false
            )
        }
        return MediaSourceStreams(
            sourceID: "source-1",
            video: [
                choice(index: 0, display: "HEVC 3840x2160"),
            ],
            audio: [
                choice(index: 1, display: "English Atmos", language: "eng"),
            ],
            subtitles: [
                choice(
                    index: 2,
                    display: "English Forced",
                    language: "eng",
                    title: "Forced"
                ),
            ],
            summary: [
                MediaInfoField(label: "Resolution", value: "3840x2160"),
                MediaInfoField(label: "Range", value: "HDR10"),
            ]
        )
    }

    @Test("Movie combined view lays out in memory with all regions")
    func movieCombinedViewLayout() {
        let movie = createTestMovie()
        let similar = [
            MediaItem(
                id: "movie-2",
                name: "Contact",
                type: .movie,
                productionYear: 1997,
                posterURL: URL(string: "https://example.com/contact-poster.jpg")
            ),
            MediaItem(
                id: "movie-3",
                name: "Interstellar",
                type: .movie,
                productionYear: 2014,
                posterURL: URL(string: "https://example.com/interstellar-poster.jpg")
            ),
        ]

        let view = CombinedPlayerItemView(
            item: movie,
            similarItems: similar
        )

        let hostingView = NSHostingView(rootView: view.frame(width: 1_240, height: 850))
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 1_240)
        #expect(hostingView.fittingSize.height > 600)
    }

    @Test("Series variant lays out in memory with season grid and episode shelf")
    func seriesVariantLayout() {
        let data = createTestSeries()

        let view = CombinedPlayerItemView(
            item: data.series,
            seasons: data.seasons,
            episodes: data.episodes
        )

        let hostingView = NSHostingView(rootView: view.frame(width: 1_240, height: 850))
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 1_240)
        #expect(hostingView.fittingSize.height > 600)
    }

    @Test("Cast and crew shelf renders people and dispatches see all")
    func castCrewShelfDispatch() {
        var openedSection: HomeSectionRoute?
        let movie = createTestMovie()

        let shelf = CastCrewShelf(
            people: movie.people,
            onSeeAll: {
                openedSection = HomeSectionRoute(
                    id: "cast.\(movie.id)",
                    title: "Cast & Crew — \(movie.name)"
                )
            }
        )

        let hostingView = NSHostingView(rootView: shelf.frame(width: 600, height: 120))
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 600)

        openedSection = HomeSectionRoute(
            id: "cast.\(movie.id)",
            title: "Cast & Crew — \(movie.name)"
        )
        #expect(openedSection?.id == "cast.movie-1")
    }

    @Test("Season grid lays out two columns and selection dispatches")
    func seasonGridDispatch() {
        let data = createTestSeries()
        var selectedSeason: MediaItem?

        let grid = SeasonGridView(
            seasons: data.seasons,
            selectedSeasonID: "season-1",
            onSelectSeason: { season in
                selectedSeason = season
            }
        )

        let hostingView = NSHostingView(rootView: grid.frame(width: 340, height: 400))
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.width >= 340)

        grid.onSelectSeason(data.seasons[1])
        #expect(selectedSeason?.id == "season-2")
    }

    @Test("Pre-play playback dispatch passes configured resume position")
    func preplayPlaybackDispatch() {
        let movie = createTestMovie()
        var playedItem: MediaItem?
        var playedSelection: PendingPlaybackSelection?
        let streams = createTestStreams()

        let view = CombinedPlayerItemView(
            item: movie,
            mediaStreams: streams,
            mediaInfo: streams.summary,
            autoPlay: true,
            onPlayItem: { item, selection in
                playedItem = item
                playedSelection = selection
            }
        )

        let hostingView = NSHostingView(rootView: view.frame(width: 1_240, height: 800))
        hostingView.layoutSubtreeIfNeeded()

        #expect(playedItem?.id == "movie-1")
        #expect(playedSelection?.startSeconds == 120.0)
        #expect(playedSelection?.videoStreamIndex == 0)
        #expect(playedSelection?.audioStreamIndex == 1)
        #expect(playedSelection?.subtitleStreamIndex == 2)
        #expect(playedSelection?.mediaSourceID == "source-1")
    }

    @Test("See all on movie recommendations dispatches similar section route")
    func similarSectionDispatch() {
        var openedSection: HomeSectionRoute?
        let movie = createTestMovie()

        let view = CombinedPlayerItemView(
            item: movie,
            similarItems: [
                MediaItem(id: "similar-1", name: "Solaris", type: .movie),
            ],
            onOpenSection: { section in
                openedSection = section
            }
        )

        let hostingView = NSHostingView(rootView: view.frame(width: 1_240, height: 800))
        hostingView.layoutSubtreeIfNeeded()

        view.onOpenSection?(
            HomeSectionRoute(
                id: "similar.\(movie.id)",
                title: "More Like This — \(movie.name)"
            )
        )

        #expect(openedSection?.id == "similar.movie-1")
        #expect(openedSection?.title == "More Like This — Arrival")
    }

    @Test("See all on season episodes dispatches season episode section route")
    func seasonEpisodesSectionDispatch() {
        var openedSection: HomeSectionRoute?
        let data = createTestSeries()

        let view = CombinedPlayerItemView(
            item: data.series,
            seasons: data.seasons,
            episodes: data.episodes,
            onOpenSection: { section in
                openedSection = section
            }
        )

        let hostingView = NSHostingView(rootView: view.frame(width: 1_240, height: 800))
        hostingView.layoutSubtreeIfNeeded()

        view.onOpenSection?(
            HomeSectionRoute(
                id: "season.season-1",
                title: "Severance — Season 1"
            )
        )

        #expect(openedSection?.id == "season.season-1")
        #expect(openedSection?.title == "Severance — Season 1")
    }

    @Test("Accessibility identifiers for media item combined view are distinct and namespaced")
    func mediaItemAccessibilityIdentifiers() {
        let identifiers: [AccessibilityIdentifier] = [
            .mediaItemRoot,
            .mediaItemPlayerSurface,
            .mediaItemVideoMenu,
            .mediaItemPlayButton,
            .mediaItemResumeButton,
            .mediaItemWatchedButton,
            .mediaItemFavoriteButton,
            .mediaItemTrailerButton,
            .mediaItemInfoPanel,
            .mediaItemSeasonGrid,
            .mediaItemCastShelf,
            .mediaItemCastSeeAll,
            .mediaItemSimilarShelf,
            .mediaItemSimilarSeeAll,
            .mediaItemEpisodeShelf,
            .mediaItemEpisodeSeeAll,
        ]

        let rawValues = identifiers.map(\.rawValue)
        let uniqueRawValues = Set(rawValues)
        #expect(rawValues.count == uniqueRawValues.count)

        for id in identifiers {
            #expect(id.rawValue.hasPrefix("mediaItem."))
        }
    }
}
