import Foundation
import LightWeaverCore

extension AdvancedSearchQuery {
    /// The diagnostic fixture items this query matches, for runs without a server.
    var fixtureMatches: [MediaItem] {
        DiagnosticMediaFixtures.allItems.filter { item in
            if let term, !term.isEmpty {
                let matchesTerm = item.name.localizedCaseInsensitiveContains(term)
                    || (item.overview?.localizedCaseInsensitiveContains(term) ?? false)
                if !matchesTerm { return false }
            }
            if !itemTypes.isEmpty && !itemTypes.contains(item.type) {
                return false
            }
            if !genres.isEmpty && !genres.allSatisfy(item.genres.contains) {
                return false
            }
            if let minYear = minYear, (item.productionYear ?? 0) < minYear {
                return false
            }
            if let maxYear = maxYear, (item.productionYear ?? Int.max) > maxYear {
                return false
            }
            if watched == .isPlayed && !item.played {
                return false
            }
            if watched == .isUnplayed && item.played {
                return false
            }
            return true
        }
    }
}
