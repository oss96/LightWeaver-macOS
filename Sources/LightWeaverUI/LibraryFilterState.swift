import Foundation

public enum LibraryWatchedFilter: String, CaseIterable, Sendable {
    case all = "All"
    case unwatched = "Unplayed"
    case watched = "Played"
}

public enum LibrarySortCriteria: String, CaseIterable, Sendable {
    case name = "Name"
    case dateAdded = "Date added"
    case premiereDate = "Release date"
    case rating = "Rating"
    case runtime = "Runtime"
}

public struct LibraryFilterState: Equatable, Sendable {
    public var sort: LibrarySortCriteria
    public var ascending: Bool
    public var watched: LibraryWatchedFilter
    public var genres: [String]

    public init(
        sort: LibrarySortCriteria = .name,
        ascending: Bool = true,
        watched: LibraryWatchedFilter = .all,
        genres: [String] = []
    ) {
        self.sort = sort
        self.ascending = ascending
        self.watched = watched
        self.genres = genres
    }

    /// Whether the filters narrow the library, which sort order alone never does.
    public var isFiltered: Bool {
        watched != .all || !genres.isEmpty
    }

    /// The active filters as the empty state names them: "Unplayed · Drama, Thriller".
    public var summary: String {
        let watched = watched == .all ? [] : [watched.rawValue]
        let genres = genres.isEmpty ? [] : [genres.joined(separator: ", ")]
        return (watched + genres).joined(separator: " · ")
    }

    /// The chosen genres in a bounded width: "Drama", "Drama, Thriller", "Drama +3".
    public var genreLabel: String? {
        guard let first = genres.first else { return nil }
        return genres.count <= 2 ? genres.joined(separator: ", ") : "\(first) +\(genres.count - 1)"
    }

    /// The same sort with every filter cleared.
    public var cleared: LibraryFilterState {
        LibraryFilterState(sort: sort, ascending: ascending)
    }

    public mutating func toggleGenre(_ genre: String, among ordered: [String]) {
        if genres.contains(genre) {
            genres.removeAll { $0 == genre }
        } else {
            let chosen = Set(genres + [genre])
            genres = ordered.filter(chosen.contains)
        }
    }
}
