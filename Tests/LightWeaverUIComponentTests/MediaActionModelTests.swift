import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverUI

private actor ActionServiceFixture: MediaActionServicing {
    private(set) var calls: [String] = []
    var accepted = true
    private var gate: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?
    private let blockFirst: Bool

    init(blockFirst: Bool = false, accepted: Bool = true) {
        self.blockFirst = blockFirst
        self.accepted = accepted
    }

    func setPlayed(itemID: String, played: Bool) async -> Bool {
        await record("played:\(itemID):\(played)")
    }

    func setFavorite(itemID: String, favorite: Bool) async -> Bool {
        await record("favorite:\(itemID):\(favorite)")
    }

    private func record(_ call: String) async -> Bool {
        calls.append(call)
        if blockFirst && calls.count == 1 {
            await withCheckedContinuation { continuation in
                gate = continuation
                started?.resume()
                started = nil
            }
        }
        return accepted
    }

    func waitForFirstCall() async {
        if !calls.isEmpty { return }
        await withCheckedContinuation { started = $0 }
    }

    func release() {
        gate?.resume()
        gate = nil
    }

    func setAccepted(_ accepted: Bool) {
        self.accepted = accepted
    }
}

@MainActor
@Suite("Confirmed shared media actions")
struct MediaActionModelTests {
    @Test("Success projects user state over stale copies while preserving their own metadata")
    func confirmedProjection() async {
        let service = ActionServiceFixture()
        let model = MediaActionModel(service: service)
        let compact = MediaItem(id: "movie", name: "Movie", type: .movie)
        let rich = MediaItem(
            id: "movie",
            name: "Movie detail",
            type: .movie,
            overview: "Detail metadata",
            genres: ["Drama"],
            resumePositionTicks: 100
        )
        #expect(await model.perform(.markWatched, for: compact))
        #expect(await model.perform(.addToFavorites, for: compact))
        let projected = model.item(rich)
        #expect(projected.played)
        #expect(projected.isFavorite)
        #expect(projected.name == rich.name)
        #expect(projected.overview == rich.overview)
        #expect(projected.resumePositionTicks == 100)
        #expect(model.items([compact, rich]).allSatisfy { $0.played && $0.isFavorite })
        #expect(await service.calls == ["played:movie:true", "favorite:movie:true"])
    }

    @Test("Failure never publishes success and reports one error toast per item")
    func failure() async {
        let toasts = ToastCenter(sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        let model = MediaActionModel(
            service: ActionServiceFixture(accepted: false), toasts: toasts
        )
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        #expect(await !model.perform(.markWatched, for: item))
        #expect(!model.item(item).played)
        #expect(toasts.toasts.map(\.message) == [
            "Couldn’t mark “Movie” as watched.",
        ])
        #expect(await !model.perform(.addToFavorites, for: item))
        #expect(!model.item(item).isFavorite)
        #expect(toasts.toasts.map(\.message) == [
            "Couldn’t add “Movie” to Favorites.",
        ])
        #expect(toasts.toasts.first?.kind == .error)
        #expect(toasts.toasts.first?.lifetime == nil)
    }

    @Test("Retry on a failed change sends the same change again and applies it")
    func retryAfterFailure() async throws {
        let service = ActionServiceFixture(accepted: false)
        let toasts = ToastCenter(sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        let model = MediaActionModel(service: service, toasts: toasts)
        var confirmed: [MediaCardOverflowCommand] = []
        model.onUserStateConfirmed = { confirmed.append($0) }
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        #expect(await !model.togglePlayed(for: item))
        await service.setAccepted(true)
        let toast = try #require(toasts.toasts.first)
        #expect(toast.action?.title == "Retry")
        toasts.performAction(toast.id)
        #expect(toasts.toasts.isEmpty)
        while await service.calls.count < 2 { await Task.yield() }
        while !model.item(item).played { await Task.yield() }
        #expect(await service.calls == ["played:movie:true", "played:movie:true"])
        #expect(confirmed == [.markWatched])
    }

    @Test("A profile reset closes the previous session's toasts")
    func resetClosesToasts() async {
        let toasts = ToastCenter(sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        let model = MediaActionModel(
            service: ActionServiceFixture(accepted: false), toasts: toasts
        )
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        #expect(await !model.togglePlayed(for: item))
        await model.perform(.addToQueue, for: item)
        let unrelated = toasts.show(.info, "Unrelated")
        #expect(toasts.toasts.count == 3)
        model.reset()
        #expect(toasts.toasts.map(\.id) == [unrelated])
    }

    @Test("Retry from a previous session never changes the account that replaced it")
    func staleRetryIsIgnored() async throws {
        let service = ActionServiceFixture(accepted: false)
        let toasts = ToastCenter(sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        let model = MediaActionModel(service: service, toasts: toasts)
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        #expect(await !model.togglePlayed(for: item))
        let retry = try #require(toasts.toasts.first?.action)
        model.reset()
        await service.setAccepted(true)
        retry.perform()
        for _ in 0..<20 { await Task.yield() }
        #expect(await service.calls == ["played:movie:true"])
        #expect(!model.item(item).played)
    }

    @Test("A Retry pressed just before a profile reset never reaches the new account")
    func retryRacingResetIsIgnored() async throws {
        let service = ActionServiceFixture(accepted: false)
        let toasts = ToastCenter(sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        let model = MediaActionModel(service: service, toasts: toasts)
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        #expect(await !model.togglePlayed(for: item))
        let toast = try #require(toasts.toasts.first)
        await service.setAccepted(true)
        toasts.performAction(toast.id)
        model.reset()
        for _ in 0..<20 { await Task.yield() }
        #expect(await service.calls == ["played:movie:true"])
        #expect(!model.item(item).played)
    }

    @Test("Queue additions announce themselves; confirmed changes stay quiet")
    func queueToasts() async {
        let toasts = ToastCenter(sleep: { _ in try await Task.sleep(for: .seconds(60)) })
        let model = MediaActionModel(service: ActionServiceFixture(), toasts: toasts)
        let item = MediaItem(id: "movie", name: "Harbor Lights", type: .movie)
        #expect(await model.perform(.markWatched, for: item))
        #expect(toasts.toasts.isEmpty)
        #expect(await model.perform(.playNext, for: item))
        #expect(await model.perform(.addToQueue, for: item))
        #expect(toasts.toasts.map(\.message) == [
            "“Harbor Lights” plays next", "Added “Harbor Lights” to the queue",
        ])
        #expect(toasts.toasts.allSatisfy { $0.kind == .info && $0.lifetime == .seconds(4) })
        toasts.closeAll()
    }

    @Test("Rapid toggles serialize and derive the second request from the first confirmation")
    func serializedToggles() async {
        let service = ActionServiceFixture(blockFirst: true)
        let model = MediaActionModel(service: service)
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        let first = Task { await model.togglePlayed(for: item) }
        await service.waitForFirstCall()
        let second = Task { await model.togglePlayed(for: item) }
        await Task.yield()
        #expect(await service.calls == ["played:movie:true"])
        #expect(!model.item(item).played)
        #expect(model.isBusy(itemID: item.id))
        await service.release()
        #expect(await first.value)
        #expect(await second.value)
        #expect(await service.calls == ["played:movie:true", "played:movie:false"])
        #expect(!model.item(item).played)
        #expect(!model.isBusy(itemID: item.id))
    }

    @Test("Profile reset prevents a previous session response from projecting into another user")
    func resetDuringRequest() async {
        let service = ActionServiceFixture(blockFirst: true)
        let model = MediaActionModel(service: service)
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        let operation = Task { await model.toggleFavorite(for: item) }
        await service.waitForFirstCall()
        model.reset()
        await service.release()
        #expect(await !operation.value)
        #expect(!model.item(item).isFavorite)
    }

    @Test("Queue actions persist while idle and receive confirmed state updates")
    func queueActions() async {
        let queue = PlayerQueueModel()
        let model = MediaActionModel(service: ActionServiceFixture(), queueModel: queue)
        let first = MediaItem(id: "first", name: "First", type: .movie)
        let second = MediaItem(id: "second", name: "Second", type: .movie)
        #expect(await model.perform(.addToQueue, for: second))
        queue.preparePlayback(PlaybackContext(item: first))
        #expect(queue.queue.items.map(\.id) == ["first", "second"])
        #expect(queue.currentItem?.id == "first")
        #expect(queue.nextItem?.id == "second")
        #expect(await model.perform(.markWatched, for: second))
        #expect(queue.nextItem?.played == true)
        #expect(
            await model.perform(.playNext, for: MediaItem(id: "next", name: "Next", type: .movie))
        )
        #expect(queue.queue.items.map(\.id) == ["first", "next", "second"])
    }
    @Test("Idle queue play-next goes first and every pending row can be removed")
    func idleQueueEditing() {
        let queue = PlayerQueueModel()
        let first = MediaItem(id: "first", name: "First", type: .movie)
        let second = MediaItem(id: "second", name: "Second", type: .movie)
        queue.enqueue(second)
        queue.enqueueNext(first)
        #expect(queue.queue.items.map(\.id) == ["first", "second"])
        #expect(!queue.hasStartedPlayback)
        queue.remove(at: 0)
        #expect(queue.queue.items.map(\.id) == ["second"])
        queue.remove(at: 0)
        #expect(queue.queue.items.isEmpty)
    }

    @Test("The first idle queue row can start playback and becomes protected only after start")
    func idleQueueStartsFirst() {
        let queue = PlayerQueueModel()
        let first = MediaItem(id: "first", name: "First", type: .movie)
        var played: MediaItem?
        queue.onPlayItem = { played = $0 }
        queue.enqueue(first)
        #expect(queue.jump(to: 0)?.id == first.id)
        #expect(played?.id == first.id)
        #expect(queue.hasStartedPlayback)
        queue.remove(at: 0)
        #expect(queue.queue.items.count == 1)
    }

    @Test("Idle shuffle includes its first pending row")
    func idleShuffleIncludesFirst() {
        let queue = PlayerQueueModel()
        let items = (0..<6).map { MediaItem(id: String($0), name: String($0), type: .movie) }
        for item in items { queue.enqueue(item) }
        var firstIDs: Set<String> = []
        for _ in 0..<30 {
            queue.shuffleQueue()
            if let first = queue.queue.items.first { firstIDs.insert(first.id) }
        }
        #expect(firstIDs.count > 1)
        #expect(Set(queue.queue.items.map(\.id)) == Set(items.map(\.id)))
        #expect(!queue.hasStartedPlayback)
    }

    @Test("A subsequent authoritative reload supersedes confirmed overrides")
    func reconcilesAuthoritativeReload() async {
        let model = MediaActionModel(service: ActionServiceFixture())
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        #expect(await model.perform(.markUnwatched, for: item))
        let token = model.beginReconciliation()
        let completed = MediaItem(id: "movie", name: "Movie", type: .movie, played: true)
        model.reconcile([completed], using: token)
        #expect(model.item(completed).played)
    }

    @Test("A load started before a write cannot erase its newer confirmation")
    func preservesWriteAfterReloadStarted() async {
        let model = MediaActionModel(service: ActionServiceFixture())
        let item = MediaItem(id: "movie", name: "Movie", type: .movie)
        #expect(await model.perform(.markWatched, for: item))
        let token = model.beginReconciliation()
        #expect(await model.perform(.markUnwatched, for: item))
        model.reconcile(
            [MediaItem(id: "movie", name: "Movie", type: .movie, played: true)],
            using: token
        )
        #expect(!model.item(item).played)
    }

}
