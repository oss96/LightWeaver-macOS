import Foundation

/// A slice of a library by sort name: the names that begin with a prefix, or that sort
/// before a bound.
public enum LibraryNameRange: Equatable, Sendable {
    case startsWith(String)
    case lessThan(String)

    public var prefix: String? {
        if case .startsWith(let prefix) = self { prefix } else { nil }
    }

    public var upperBound: String? {
        if case .lessThan(let bound) = self { bound } else { nil }
    }
}

/// Where each A–Z rail letter starts in a library sorted by name, from the number of items
/// whose sort name begins with it. `#` holds the items that sort before A; whatever sorts
/// after Z, such as accented initials, follows Z and has no rail entry.
public struct LibraryLetterIndex: Equatable, Sendable {
    public static let letters = (65...90).map { String(UnicodeScalar($0)) }
    public static let other = "#"

    public let counts: [String: Int]
    /// Items that sort after Z.
    public let trailing: Int

    public init(total: Int, leading: Int, letterCounts: [String: Int]) {
        var counts = letterCounts
        counts[Self.other] = leading
        self.counts = counts
        trailing = max(0, total - counts.values.reduce(0, +))
    }

    public func hasItems(_ letter: String) -> Bool {
        (counts[letter] ?? 0) > 0
    }

    /// The index of the first item filed under `letter` in the given direction.
    public func offset(of letter: String, ascending: Bool) -> Int {
        let order = [Self.other] + Self.letters
        let sequence = ascending ? order : order.reversed()
        let preceding = sequence.prefix { $0 != letter }.reduce(0) { $0 + (counts[$1] ?? 0) }
        return ascending ? preceding : trailing + preceding
    }

    /// The rail letter an item is filed under, by its displayed name.
    public static func letter(for name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard let first = folded.first.map({ String($0).uppercased() }), letters.contains(first)
        else { return other }
        return first
    }
}

/// One position on the A–Z rail. In a short window every other letter is drawn as a dot
/// that still resolves to its letter.
public struct LibraryRailEntry: Identifiable, Equatable, Sendable {
    public static let all = "All"

    public let id: String
    public let label: String

    public var isDot: Bool { label != id }

    public static func entries(compact: Bool) -> [LibraryRailEntry] {
        [LibraryRailEntry(id: all, label: all), LibraryRailEntry(id: "#", label: "#")]
            + LibraryLetterIndex.letters.enumerated().map { index, letter in
                let label = compact && !index.isMultiple(of: 2) ? "•" : letter
                return LibraryRailEntry(id: letter, label: label)
            }
    }
}
