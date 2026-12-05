import Foundation
import LightWeaverCore
import Observation

public protocol MediaActionServicing: Sendable {
    func setPlayed(itemID: String, played: Bool) async -> Bool
    func setFavorite(itemID: String, favorite: Bool) async -> Bool
}

extension JellyfinService: MediaActionServicing {}

public struct MediaActionReconciliation: Sendable {
    fileprivate let revisions: [String: UUID]
}

@MainActor
@Observable
public final class MediaActionModel {
    public let queueModel: PlayerQueueModel

    /// Runs after the server confirms a watched or favourite change, so pages can reload.
    @ObservationIgnored public var onUserStateConfirmed: (
        @MainActor (MediaCardOverflowCommand) -> Void
    )?
    /// Runs for each item whose override a fresh server answer replaced, so pages that keep
    /// their own copies, such as a person's filmography, can take the confirmed state.
    @ObservationIgnored public var onAuthoritativeUserState: (@MainActor (MediaItem) -> Void)?

    private struct PendingAction {
        let id: UUID
        let task: Task<Bool, Never>
    }

    fileprivate enum Mutation {
        case played(Bool)
        case favorite(Bool)
        case togglePlayed
        case toggleFavorite
    }

    private let service: any MediaActionServicing
    private let toasts: ToastCenter?
    private var playedOverrides: [String: Bool] = [:]
    private var favoriteOverrides: [String: Bool] = [:]
    private var pending: [String: PendingAction] = [:]
    private var sessionID = UUID()
    private var revisions: [String: UUID] = [:]
    private var shownToasts: Set<Toast.ID> = []

    /// `toasts` reports queue additions and failed changes, the latter with Retry.
    public init(
        service: any MediaActionServicing,
        queueModel: PlayerQueueModel = PlayerQueueModel(),
        toasts: ToastCenter? = nil
    ) {
        self.service = service
        self.queueModel = queueModel
        self.toasts = toasts
    }

    public func item(_ item: MediaItem) -> MediaItem {
        guard playedOverrides[item.id] != nil || favoriteOverrides[item.id] != nil else {
            return item
        }
        return item.withUserState(
            played: playedOverrides[item.id] ?? item.played,
            favorite: favoriteOverrides[item.id] ?? item.isFavorite
        )
    }

    public func items(_ items: [MediaItem]) -> [MediaItem] {
        items.map(item)
    }

    public func isBusy(itemID: String) -> Bool {
        pending[itemID] != nil
    }

    @discardableResult
    public func perform(_ command: MediaCardOverflowCommand, for item: MediaItem) async -> Bool {
        switch command {
        case .markWatched: return await mutate(.played(true), item: item)
        case .markUnwatched: return await mutate(.played(false), item: item)
        case .addToFavorites: return await mutate(.favorite(true), item: item)
        case .removeFromFavorites: return await mutate(.favorite(false), item: item)
        case .playNext:
            queueModel.enqueueNext(self.item(item))
            showToast(.info, "“\(item.name)” plays next")
            return true
        case .addToQueue:
            queueModel.enqueue(self.item(item))
            showToast(.info, "Added “\(item.name)” to the queue")
            return true
        case .download: return false
        }
    }

    @discardableResult
    public func togglePlayed(for item: MediaItem) async -> Bool {
        await mutate(.togglePlayed, item: item)
    }

    @discardableResult
    public func toggleFavorite(for item: MediaItem) async -> Bool {
        await mutate(.toggleFavorite, item: item)
    }

    public func beginReconciliation() -> MediaActionReconciliation {
        MediaActionReconciliation(revisions: revisions.filter { pending[$0.key] == nil })
    }

    public func reconcile(
        _ authoritativeItems: [MediaItem], using token: MediaActionReconciliation
    ) {
        for item in authoritativeItems {
            guard let revision = token.revisions[item.id],
                  revisions[item.id] == revision, pending[item.id] == nil
            else { continue }
            playedOverrides[item.id] = nil
            favoriteOverrides[item.id] = nil
            revisions[item.id] = nil
            queueModel.updateUserState(
                itemID: item.id,
                played: item.played,
                favorite: item.isFavorite
            )
            onAuthoritativeUserState?(item)
        }
    }

    public func reset() {
        sessionID = UUID()
        for operation in pending.values { operation.task.cancel() }
        pending = [:]
        playedOverrides = [:]
        favoriteOverrides = [:]
        revisions = [:]
        queueModel.clearQueue()
        for id in shownToasts { toasts?.close(id) }
        shownToasts = []
    }

    private func mutate(_ mutation: Mutation, item: MediaItem) async -> Bool {
        let predecessor = pending[item.id]?.task
        let actionID = UUID()
        let sessionID = sessionID
        let task = Task { @MainActor in
            _ = await predecessor?.value
            guard !Task.isCancelled, self.sessionID == sessionID else { return false }
            return await self.execute(mutation, item: item, sessionID: sessionID)
        }
        pending[item.id] = PendingAction(id: actionID, task: task)
        let accepted = await task.value
        if pending[item.id]?.id == actionID { pending[item.id] = nil }
        return accepted
    }
    private func execute(_ mutation: Mutation, item: MediaItem, sessionID: UUID) async -> Bool {
        let confirmed = self.item(item)
        let accepted: Bool
        let resolved: Mutation
        switch mutation {
        case .togglePlayed: resolved = .played(!confirmed.played)
        case .toggleFavorite: resolved = .favorite(!confirmed.isFavorite)
        default: resolved = mutation
        }
        switch resolved {
        case .played(let value):
            DiagnosticLogStore.shared.record(
                .details,
                .mediaCard,
                .watched,
                fields: [.enabled: .flag(value)]
            )
            accepted = await service.setPlayed(itemID: item.id, played: value)
        case .favorite(let value):
            DiagnosticLogStore.shared.record(
                .details,
                .mediaCard,
                .favorite,
                fields: [.enabled: .flag(value)]
            )
            accepted = await service.setFavorite(itemID: item.id, favorite: value)
        case .togglePlayed, .toggleFavorite: return false
        }
        guard !Task.isCancelled, self.sessionID == sessionID else { return false }
        DiagnosticLogStore.shared.record(
            .details,
            .mediaCard,
            .finish,
            fields: [.success: .flag(accepted)]
        )
        guard let command = resolved.command else { return accepted }
        if accepted {
            apply(resolved, item: item)
            onUserStateConfirmed?(command)
        } else {
            reportFailure(command, item: item)
        }
        return accepted
    }

    private func reportFailure(_ command: MediaCardOverflowCommand, item: MediaItem) {
        let name = "“\(item.name)”"
        let change = switch command {
        case .markUnwatched: "mark \(name) as unwatched"
        case .addToFavorites: "add \(name) to Favorites"
        case .removeFromFavorites: "remove \(name) from Favorites"
        default: "mark \(name) as watched"
        }
        let sessionID = sessionID
        showToast(
            .error,
            "Couldn’t \(change).",
            action: ToastAction("Retry") { [weak self] in
                Task { [weak self] in
                    guard let self, self.sessionID == sessionID else { return }
                    await self.perform(command, for: item)
                }
            },
            key: "mediaAction.\(item.id)"
        )
    }

    private func showToast(
        _ kind: ToastKind, _ message: String, action: ToastAction? = nil, key: String? = nil
    ) {
        shownToasts = shownToasts.filter { id in toasts?.toasts.contains { $0.id == id } == true }
        if let id = toasts?.show(kind, message, action: action, key: key) {
            shownToasts.insert(id)
        }
    }

    private func apply(_ mutation: Mutation, item: MediaItem) {
        switch mutation {
        case .played(let value): playedOverrides[item.id] = value
        case .favorite(let value): favoriteOverrides[item.id] = value
        case .togglePlayed, .toggleFavorite: return
        }
        revisions[item.id] = UUID()
        let confirmed = self.item(item)
        queueModel.updateUserState(
            itemID: item.id,
            played: confirmed.played,
            favorite: confirmed.isFavorite
        )
    }

}

extension MediaActionModel.Mutation {
    /// The explicit command this change carries out; nil for an unresolved toggle.
    var command: MediaCardOverflowCommand? {
        switch self {
        case .played(let value): value ? .markWatched : .markUnwatched
        case .favorite(let value): value ? .addToFavorites : .removeFromFavorites
        case .togglePlayed, .toggleFavorite: nil
        }
    }
}

extension MediaItem {
    func withUserState(played: Bool, favorite: Bool) -> MediaItem {
        MediaItem(
            id: id,
            name: name,
            type: type,
            parentID: parentID,
            seriesID: seriesID,
            seriesName: seriesName,
            seasonID: seasonID,
            seasonName: seasonName,
            indexNumber: indexNumber,
            parentIndexNumber: parentIndexNumber,
            productionYear: productionYear,
            premiereDate: premiereDate,
            runtimeTicks: runtimeTicks,
            overview: overview,
            communityRating: communityRating,
            officialRating: officialRating,
            genres: genres,
            resumePositionTicks: resumePositionTicks,
            playedPercentage: playedPercentage,
            played: played,
            isFavorite: favorite,
            people: people,
            collectionType: collectionType,
            providerIDs: providerIDs,
            trailerURL: trailerURL,
            primaryImageTag: primaryImageTag,
            backdropImageTag: backdropImageTag,
            chapters: chapters,
            seriesPosterURL: seriesPosterURL,
            posterURL: posterURL,
            backdropURL: backdropURL,
            thumbURL: thumbURL
        )
    }
}
