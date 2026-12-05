import Foundation

/// A person's own page data: who they are, when and where they were born.
public struct PersonDetails: Equatable, Sendable {
    public let id: String
    public let name: String
    public let overview: String?
    public let birthDate: Date?
    public let deathDate: Date?
    public let birthplace: String?
    public let imageURL: URL?

    public init(
        id: String,
        name: String,
        overview: String? = nil,
        birthDate: Date? = nil,
        deathDate: Date? = nil,
        birthplace: String? = nil,
        imageURL: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.overview = overview
        self.birthDate = birthDate
        self.deathDate = deathDate
        self.birthplace = birthplace
        self.imageURL = imageURL
    }
}

/// The part a person had in a title, ordered as the filmography lists its sections.
public enum CreditRole: Hashable, Sendable, Comparable {
    case actor
    case director
    case writer
    case producer
    case composer
    case other(String)

    /// Maps Jellyfin's person kind; a guest star counts as an actor.
    public init(kind: String?) {
        switch kind?.lowercased() {
        case "actor", "gueststar": self = .actor
        case "director": self = .director
        case "writer": self = .writer
        case "producer": self = .producer
        case "composer": self = .composer
        case let lowered? where !lowered.isEmpty && lowered != "unknown":
            self = .other(Self.spaced(kind ?? lowered))
        default: self = .other("Other")
        }
    }

    public var title: String {
        switch self {
        case .actor: "Actor"
        case .director: "Director"
        case .writer: "Writer"
        case .producer: "Producer"
        case .composer: "Composer"
        case .other(let name): name
        }
    }

    private var rank: Int {
        switch self {
        case .actor: 0
        case .director: 1
        case .writer: 2
        case .producer: 3
        case .composer: 4
        case .other: 5
        }
    }

    public static func < (lhs: CreditRole, rhs: CreditRole) -> Bool {
        lhs.rank == rhs.rank ? lhs.title < rhs.title : lhs.rank < rhs.rank
    }

    /// "AlbumArtist" → "Album Artist".
    private static func spaced(_ kind: String) -> String {
        var result = ""
        for character in kind {
            if character.isUppercase, !result.isEmpty { result.append(" ") }
            result.append(character)
        }
        return result.prefix(1).uppercased() + result.dropFirst()
    }
}

/// One title in a filmography, in one role; a title with several roles yields several.
public struct PersonCredit: Equatable, Identifiable, Sendable {
    public let item: MediaItem
    public let role: CreditRole
    /// The character played, for actor credits.
    public let character: String?

    public var id: String { "\(role.title).\(item.id)" }

    public init(item: MediaItem, role: CreditRole, character: String? = nil) {
        self.item = item
        self.role = role
        self.character = character.flatMap { $0.isEmpty ? nil : $0 }
    }
}
