import Foundation
import LightWeaverCore
import Observation

/// The four poster sizes the Display slider snaps to.
public enum LibraryPosterSize: Int, CaseIterable, Codable, Sendable {
    case small
    case medium
    case large
    case extraLarge

    /// The narrowest a poster may become before the grid drops a column.
    public var minimumWidth: CGFloat {
        switch self {
        case .small: 120
        case .medium: 150
        case .large: 206
        case .extraLarge: 260
        }
    }

    public var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .extraLarge: "Extra large"
        }
    }
}

public struct LibraryDisplayOptions: Codable, Equatable, Sendable {
    public var posterSize: LibraryPosterSize
    public var showsTitles: Bool
    public var showsWatchedBadge: Bool

    public init(
        posterSize: LibraryPosterSize = .medium,
        showsTitles: Bool = true,
        showsWatchedBadge: Bool = true
    ) {
        self.posterSize = posterSize
        self.showsTitles = showsTitles
        self.showsWatchedBadge = showsWatchedBadge
    }
}

/// Display options remembered per library.
@MainActor
@Observable
public final class LibraryDisplayOptionsStore {
    public private(set) var optionsByLibrary: [String: LibraryDisplayOptions]

    private let defaults: UserDefaults
    private let key: String

    public init(
        defaults: UserDefaults = .standard,
        key: String = "LightWeaver.libraryDisplayOptions"
    ) {
        self.defaults = defaults
        self.key = key
        optionsByLibrary = defaults.data(forKey: key)
            .flatMap { try? JSONDecoder().decode([String: LibraryDisplayOptions].self, from: $0) }
            ?? [:]
    }

    public func options(for libraryID: String?) -> LibraryDisplayOptions {
        libraryID.flatMap { optionsByLibrary[$0] } ?? LibraryDisplayOptions()
    }

    public func update(_ libraryID: String?, _ change: (inout LibraryDisplayOptions) -> Void) {
        guard let libraryID else { return }
        DiagnosticLogStore.shared.record(.library, .displayOptions, .change)
        var options = options(for: libraryID)
        change(&options)
        optionsByLibrary[libraryID] = options
        if let data = try? JSONEncoder().encode(optionsByLibrary) {
            defaults.set(data, forKey: key)
        }
    }
}
