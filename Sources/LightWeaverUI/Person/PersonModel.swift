import Foundation
import LightWeaverCore
import Observation

public protocol PersonServicing: Sendable {
    func person(personID: String) async throws -> PersonDetails?
    func filmography(personID: String) async throws -> [PersonCredit]
}

extension JellyfinService: PersonServicing {}

/// How the filmography orders the titles inside each role.
public enum PersonCreditSort: String, CaseIterable, Identifiable, Sendable {
    case newest = "Newest"
    case oldest = "Oldest"
    case name = "Name"

    public var id: String { rawValue }
}

/// One role's titles on the person page.
public struct PersonCreditSection: Equatable, Identifiable, Sendable {
    public let role: CreditRole
    public let credits: [PersonCredit]

    public var id: String { role.title }
}

/// A person's page: their details, their credits grouped by role, and the role and order the
/// user picked, which outlive an outage because the model lives as long as its page.
@MainActor
@Observable
public final class PersonModel {
    public let personID: String
    public let fallbackName: String
    public private(set) var details: PersonDetails?
    public private(set) var credits: [PersonCredit] = []
    public private(set) var isLoading = false
    public private(set) var errorMessage: String?
    /// The one role shown, or nil for every role in its own section.
    public var selectedRole: CreditRole?
    public var sort: PersonCreditSort = .newest
    public var isBioExpanded = false

    @ObservationIgnored public var unreachableReporter: (@MainActor () -> UnreachableReport)?
    @ObservationIgnored private let service: (any PersonServicing)?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    private var hasLoaded = false

    public init(personID: String, name: String, service: (any PersonServicing)?) {
        self.personID = personID
        self.fallbackName = name
        self.service = service
    }

    public var name: String { details?.name ?? fallbackName }

    /// Loads the page the first time it appears, and again when the last attempt failed.
    @discardableResult
    public func start() -> Task<Void, Never>? {
        guard !hasLoaded || errorMessage != nil, !isLoading else { return nil }
        return load()
    }

    @discardableResult
    public func load() -> Task<Void, Never> {
        loadTask?.cancel()
        generation += 1
        let current = generation
        isLoading = true
        errorMessage = nil
        let task = Task { await fetch(generation: current) }
        loadTask = task
        return task
    }

    /// Stops the request under way, as when the profile it loaded with is replaced.
    public func cancel() {
        loadTask?.cancel()
        generation += 1
        isLoading = false
    }

    private func fetch(generation current: Int) async {
        let report = unreachableReporter?()
        guard let service else {
            finish(error: "Not connected to server", generation: current)
            return
        }
        do {
            async let person = service.person(personID: personID)
            async let filmography = service.filmography(personID: personID)
            let (loadedPerson, loadedCredits) = try await (person, filmography)
            guard !Task.isCancelled, current == generation else { return }
            details = loadedPerson
            credits = loadedCredits
            hasLoaded = true
            finish(error: nil, generation: current)
        } catch {
            guard !Task.isCancelled, current == generation else { return }
            if ServerReachability.isUnreachable(error) {
                report?(ServerReachability.reason(for: error))
            }
            finish(error: error.localizedDescription, generation: current)
        }
    }

    /// Takes the server's confirmed watched and favourite state for `item` into the kept
    /// credits, so they stay right once the shared override is cleared.
    public func adoptUserState(of item: MediaItem) {
        guard credits.contains(where: { $0.item.id == item.id }) else { return }
        credits = credits.map { credit in
            guard credit.item.id == item.id else { return credit }
            return PersonCredit(
                item: credit.item.withUserState(played: item.played, favorite: item.isFavorite),
                role: credit.role,
                character: credit.character
            )
        }
    }

    private func finish(error: String?, generation current: Int) {
        guard current == generation else { return }
        errorMessage = error
        isLoading = false
    }

    // MARK: - Presentation

    /// Every role the person has, in section order, with how many titles each holds.
    public var roleCounts: [(role: CreditRole, count: Int)] {
        Dictionary(grouping: credits, by: \.role)
            .map { (role: $0.key, count: $0.value.count) }
            .sorted { $0.role < $1.role }
    }

    /// The role actually shown: the picked one while the person still has it.
    public var effectiveRole: CreditRole? {
        guard let selectedRole, credits.contains(where: { $0.role == selectedRole }) else {
            return nil
        }
        return selectedRole
    }

    public var sections: [PersonCreditSection] {
        roleCounts
            .filter { effectiveRole == nil || $0.role == effectiveRole }
            .map { entry in
                PersonCreditSection(
                    role: entry.role,
                    credits: sorted(credits.filter { $0.role == entry.role })
                )
            }
    }

    /// "Actor · Director · Writer".
    public var rolesLine: String {
        roleCounts.map(\.role.title).joined(separator: " · ")
    }

    /// "Born 12 March 1978 · Lisbon", with the date of death when there is one.
    public var lifeLine: String {
        let format = Date.FormatStyle(date: .long, time: .omitted)
        var parts: [String] = []
        if let birth = details?.birthDate { parts.append("Born \(birth.formatted(format))") }
        if let death = details?.deathDate { parts.append("Died \(death.formatted(format))") }
        if let place = details?.birthplace { parts.append(place) }
        return parts.joined(separator: " · ")
    }

    /// "as Mara Quill · 2025" for an actor credit, the year otherwise.
    public static func caption(for credit: PersonCredit) -> String {
        let parts = captionParts(for: credit)
        return [parts.lead, parts.trailing].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// The caption split where it may truncate: the character leads and gives way first,
    /// the year trails and always shows.
    public static func captionParts(for credit: PersonCredit) -> (lead: String, trailing: String) {
        let year = credit.item.productionYear.map(String.init) ?? ""
        guard let character = credit.character else { return (year, "") }
        return ("as \(character)", year)
    }

    private func sorted(_ credits: [PersonCredit]) -> [PersonCredit] {
        credits.sorted { lhs, rhs in
            let names = lhs.item.name.localizedStandardCompare(rhs.item.name)
            let lhsYear = lhs.item.productionYear ?? 0
            let rhsYear = rhs.item.productionYear ?? 0
            switch sort {
            case .name:
                return names == .orderedAscending
            case .newest where lhsYear != rhsYear:
                return lhsYear > rhsYear
            case .oldest where lhsYear != rhsYear:
                return lhsYear < rhsYear
            default:
                return names == .orderedAscending
            }
        }
    }
}
