import Foundation
import LightWeaverCore

@testable import LightWeaverUI

actor ControlledBrowseService: BrowseServicing {
    struct Request: Sendable {
        let parentID: String
        let startIndex: Int
        let limit: Int
        let filters: LibraryFilterState
    }

    struct CountRequest: Sendable {
        let filters: LibraryFilterState
        let name: LibraryNameRange?

        var nameStartsWith: String? { name?.prefix }
    }

    let isConnected = true
    private(set) var requests: [Request] = []
    private(set) var countRequests: [CountRequest] = []
    private let letterCounts: [String: Int]
    private let genreCounts: [String: Int]
    private var pending: [Int: CheckedContinuation<MediaItemPage, any Error>] = [:]
    private var waiting: [(Int, CheckedContinuation<Void, Never>)] = []
    private var discoveryFailures: Int
    private var sectionFailures: Int
    private let delayGenres: Bool
    private let sourceChoices: [MediaSourceChoice]
    private var pendingGenres: CheckedContinuation<[String], any Error>?
    private var genresWaiter: CheckedContinuation<Void, Never>?
    private(set) var discoveryCalls = 0

    init(
        discoveryFailures: Int = 0,
        sectionFailures: Int = 0,
        delayGenres: Bool = false,
        sourceChoices: [MediaSourceChoice] = [],
        letterCounts: [String: Int] = [:],
        genreCounts: [String: Int] = [:]
    ) {
        self.letterCounts = letterCounts
        self.genreCounts = genreCounts
        self.discoveryFailures = discoveryFailures
        self.sectionFailures = sectionFailures
        self.delayGenres = delayGenres
        self.sourceChoices = sourceChoices
    }

    func waitForGenres() async {
        if pendingGenres != nil { return }
        await withCheckedContinuation { genresWaiter = $0 }
    }

    func completeGenres() {
        pendingGenres?.resume(returning: ["Drama"])
        pendingGenres = nil
    }

    func waitForRequest(_ count: Int) async {
        if requests.count >= count { return }
        await withCheckedContinuation { waiting.append((count, $0)) }
    }

    func complete(_ index: Int, items: [MediaItem], total: Int) {
        pending.removeValue(forKey: index)?.resume(
            returning: MediaItemPage(items: items, totalCount: total)
        )
    }

    func fail(_ index: Int) {
        pending.removeValue(forKey: index)?.resume(throwing: URLError(.networkConnectionLost))
    }

    func libraries() async throws -> [MediaItem] {
        discoveryCalls += 1
        if discoveryFailures > 0 {
            discoveryFailures -= 1
            throw URLError(.networkConnectionLost)
        }
        return [MediaItem(id: "library", name: "Movies")]
    }
    func genres(parentID: String?) async throws -> [String] {
        guard delayGenres else { return ["Drama"] }
        return try await withCheckedThrowingContinuation {
            pendingGenres = $0
            genresWaiter?.resume()
            genresWaiter = nil
        }
    }
    func resumeItems(limit: Int) async throws -> [MediaItem] { [] }
    func nextUp(limit: Int) async throws -> [MediaItem] { [] }
    func latest(libraryIDs: [String], limitPerLibrary: Int) async throws -> [MediaItem] { [] }
    func item(itemID: String) async throws -> MediaItem? {
        try failSectionIfNeeded()
        return MediaItem(id: itemID, name: "Season", type: .season, seriesID: "series")
    }
    func seasons(seriesID: String) async throws -> [MediaItem] { [] }
    func seriesEpisodes(seriesID: String) async throws -> [MediaItem] { [] }
    func episodes(seriesID: String, seasonID: String) async throws -> [MediaItem] {
        [MediaItem(id: "episode", name: "Episode")]
    }
    func similar(itemID: String, limit: Int) async throws -> [MediaItem] {
        try failSectionIfNeeded()
        return [MediaItem(id: "similar", name: "Similar")]
    }
    private func failSectionIfNeeded() throws {
        if sectionFailures > 0 {
            sectionFailures -= 1
            throw URLError(.networkConnectionLost)
        }
    }
    func mediaStreams(itemID: String) async throws -> MediaSourceStreams? {
        sourceChoices.first?.streams
    }
    func mediaSources(itemID: String) async throws -> [MediaSourceChoice] { sourceChoices }

    func browseItems(
        parentID: String, startIndex: Int, limit: Int, filters: LibraryFilterState
    ) async throws -> MediaItemPage {
        let index = requests.count
        requests.append(Request(
            parentID: parentID, startIndex: startIndex, limit: limit, filters: filters
        ))
        return try await withCheckedThrowingContinuation { continuation in
            pending[index] = continuation
            let ready = waiting.filter { $0.0 <= requests.count }
            waiting.removeAll { $0.0 <= requests.count }
            ready.forEach { $0.1.resume() }
        }
    }

    func browseCount(
        parentID: String, filters: LibraryFilterState, name: LibraryNameRange?
    ) async throws -> Int {
        countRequests.append(CountRequest(filters: filters, name: name))
        switch name {
        case .startsWith(let prefix): return letterCounts[prefix] ?? 0
        case .lessThan: return letterCounts[LibraryLetterIndex.other] ?? 0
        case nil: return filters.genres.first.flatMap { genreCounts[$0] } ?? 0
        }
    }

    func resumePaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        try await browseItems(
            parentID: "resume", startIndex: startIndex, limit: limit, filters: .init()
        )
    }
    func nextUpPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        try await browseItems(
            parentID: "nextUp", startIndex: startIndex, limit: limit, filters: .init()
        )
    }
    func latestPaged(startIndex: Int, limit: Int) async throws -> MediaItemPage {
        try await browseItems(
            parentID: "latest", startIndex: startIndex, limit: limit, filters: .init()
        )
    }
}
