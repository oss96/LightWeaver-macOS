import Foundation
import LightWeaverCore
import Observation

/// The lifecycle state of the Up Next countdown overlay.
public enum UpNextState: Equatable, Sendable {
    /// Not armed or inactive.
    case idle
    /// Actively counting down towards auto-advancing to `nextItem`.
    case countingDown(secondsRemaining: Int, nextItem: MediaItem)
    /// Manual prompt to play the next item when auto-play is turned off in settings.
    case manualOffer(nextItem: MediaItem)
    /// Dismissed by the user for the current media item.
    case dismissed
}

/// Observable state machine for the playback queue and Up Next countdown.
///
/// Drives queue transitions, Up Next auto-advance, and the Up Next sheet presentation.
/// Conforms to `@MainActor` and `@Observable` so SwiftUI views bind directly without
/// round-tripping through controllers or non-UI events.
@MainActor
@Observable
public final class PlayerQueueModel {
    public private(set) var hasStartedPlayback = false
    private var playbackHasEnded = false
    public private(set) var queue: PlayQueue
    public private(set) var upNextState: UpNextState = .idle
    public var isServerOwned = false
    public var onServerAdvance: (() -> Void)?
    public var isQueueSheetPresented: Bool = false

    public var autoPlayNextEpisode: Bool
    public var autoPlayCountdownSeconds: Int

    /// Optional fallback next item for single-item playback when the queue itself is empty
    /// but the series neighbor is known.
    public var adjacentNextItem: MediaItem?

    /// Called when the queue state machine initiates playback of a media item.
    public var onPlayItem: ((MediaItem) -> Void)?

    public var canAutomaticallyAdvance: () -> Bool = { true }

    public init(
        queue: PlayQueue = PlayQueue(),
        autoPlayNextEpisode: Bool = true,
        autoPlayCountdownSeconds: Int = 10,
        adjacentNextItem: MediaItem? = nil
    ) {
        self.queue = queue
        hasStartedPlayback = queue.current != nil
        self.autoPlayNextEpisode = autoPlayNextEpisode
        self.autoPlayCountdownSeconds = max(3, autoPlayCountdownSeconds)
        self.adjacentNextItem = adjacentNextItem
    }

    public var currentItem: MediaItem? {
        queue.current
    }

    public var nextItem: MediaItem? {
        queue.next ?? adjacentNextItem
    }

    public var previousItem: MediaItem? {
        queue.previous
    }

    public var hasNext: Bool {
        nextItem != nil
    }

    public var hasPrevious: Bool {
        previousItem != nil
    }

    public var isUpNextActive: Bool {
        switch upNextState {
        case .countingDown, .manualOffer:
            true
        case .idle, .dismissed:
            false
        }
    }

    // MARK: - Playback ticks & Up Next State Machine

    /// Evaluates Up Next state transitions on playback progress updates.
    ///
    /// The countdown honors pause and buffering states by suspending decrements, and disarms
    /// if the user seeks backward before the countdown trigger point.
    public func updatePlayback(
        timePos: Double,
        duration: Double,
        isPaused: Bool,
        isBuffering: Bool
    ) {
        guard !isServerOwned, !playbackHasEnded, duration > 0, duration.isFinite, timePos >= 0
        else { return }
        if autoPlayNextEpisode, !canAutomaticallyAdvance() {
            if upNextState != .dismissed { upNextState = .idle }
            return
        }
        let remaining = duration - timePos
        let threshold = Double(autoPlayCountdownSeconds)

        if handleSeekBack(remaining: remaining, threshold: threshold) {
            return
        }

        if remaining <= threshold {
            stepUpNext(remaining: remaining, isPaused: isPaused, isBuffering: isBuffering)
        }
    }

    private func handleSeekBack(remaining: Double, threshold: Double) -> Bool {
        guard remaining > threshold + 1.0 else { return false }
        if upNextState != .idle && upNextState != .dismissed {
            upNextState = .idle
        }
        return true
    }

    private func stepUpNext(remaining: Double, isPaused: Bool, isBuffering: Bool) {
        switch upNextState {
        case .dismissed, .manualOffer:
            break

        case .idle:
            armUpNext(remaining: remaining)

        case .countingDown(let currentSecs, let next):
            guard !isPaused, !isBuffering else { return }
            let remainingSecs = max(0, min(currentSecs, Int(ceil(remaining))))
            if remainingSecs <= 0 {
                triggerAutoAdvance(to: next)
            } else {
                upNextState = .countingDown(secondsRemaining: remainingSecs, nextItem: next)
            }
        }
    }

    private func armUpNext(remaining: Double) {
        guard let next = nextItem else { return }
        if autoPlayNextEpisode {
            let seconds = max(1, min(autoPlayCountdownSeconds, Int(ceil(remaining))))
            upNextState = .countingDown(secondsRemaining: seconds, nextItem: next)
        } else {
            upNextState = .manualOffer(nextItem: next)
        }
    }

    public func playbackReachedEnd(duration: Double) {
        guard !isServerOwned, !playbackHasEnded, autoPlayNextEpisode,
              canAutomaticallyAdvance(),
              duration > 0, duration.isFinite, upNextState != .dismissed,
              let next = nextItem else { return }
        triggerAutoAdvance(to: next)
    }

    /// Manually triggers playback of the currently armed Up Next item immediately.
    public func playNowUpNext() {
        if isServerOwned { onServerAdvance?(); return }
        DiagnosticLogStore.shared.record(.player, .upNext, .start)
        switch upNextState {
        case .countingDown(_, let next), .manualOffer(let next):
            triggerAutoAdvance(to: next)
        case .idle, .dismissed:
            if let next = nextItem {
                triggerAutoAdvance(to: next)
            }
        }
    }

    /// Dismisses the Up Next prompt for the remainder of the current item.
    public func dismissUpNext() {
        DiagnosticLogStore.shared.record(.player, .upNext, .dismiss)
        upNextState = .dismissed
    }

    /// Resets Up Next to idle, for instance when a new media item loads.
    public func resetUpNext() {
        upNextState = .idle
    }

    private func triggerAutoAdvance(to item: MediaItem) {
        upNextState = .idle
        if queue.next?.id == item.id {
            _ = queue.moveNext()
        }
        onPlayItem?(item)
    }

    // MARK: - Queue Operations

    public func setQueue(_ items: [MediaItem], startIndex: Int = 0) {
        playbackHasEnded = false
        queue.set(items, startIndex: startIndex)
        hasStartedPlayback = !items.isEmpty
        upNextState = .idle
    }

    public func preparePlayback(_ context: PlaybackContext) {
        playbackHasEnded = false
        if let index = queue.items.firstIndex(where: { $0.id == context.item.id }) {
            var items = queue.items
            items[index] = context.item
            queue = PlayQueue(items: items, startIndex: index)
            hasStartedPlayback = true
            upNextState = .idle
            return
        }
        let pendingItems = hasStartedPlayback
            ? Array(queue.items.dropFirst(queue.currentIndex + 1))
            : queue.items
        let base = context.episodes.isEmpty ? [context.item] : context.episodes
        let ids = Set(base.map(\.id))
        queue.set(
            base + pendingItems.filter { !ids.contains($0.id) },
            startIndex: context.startIndex
        )
        hasStartedPlayback = true
        upNextState = .idle
    }

    public func updateUserState(itemID: String, played: Bool, favorite: Bool) {
        queue = PlayQueue(
            items: queue.items.map {
                $0.id == itemID ? $0.withUserState(played: played, favorite: favorite) : $0
            },
            startIndex: queue.currentIndex
        )
    }

    public func enqueue(_ item: MediaItem) {
        guard !isServerOwned else { return }
        DiagnosticLogStore.shared.record(.queue, .queue, .add)
        queue.enqueue(item)
    }

    public func enqueueNext(_ item: MediaItem) {
        guard !isServerOwned else { return }
        DiagnosticLogStore.shared.record(.queue, .upNext, .add)
        if hasStartedPlayback {
            queue.enqueueNext(item)
        } else {
            queue = PlayQueue(items: [item] + queue.items, startIndex: 0)
        }
    }

    public func remove(at index: Int) {
        guard !isServerOwned else { return }
        DiagnosticLogStore.shared.record(.queue, .queue, .remove)
        if !hasStartedPlayback {
            guard queue.items.indices.contains(index) else { return }
            var items = queue.items
            items.remove(at: index)
            queue = PlayQueue(items: items, startIndex: items.isEmpty ? -1 : 0)
        } else {
            queue.remove(at: index)
        }
    }

    public func move(from sourceIndex: Int, to destinationIndex: Int) {
        guard !isServerOwned else { return }
        DiagnosticLogStore.shared.record(.queue, .queue, .reorder)
        queue.move(from: sourceIndex, to: destinationIndex)
    }

    public func clearQueue() {
        guard !isServerOwned else { return }
        DiagnosticLogStore.shared.record(.queue, .queue, .clear)
        queue.clear()
        hasStartedPlayback = false
        upNextState = .idle
    }

    public func endPlayback() {
        hasStartedPlayback = false
        playbackHasEnded = true
        upNextState = .idle
    }

    public func shuffleQueue() {
        guard !isServerOwned else { return }
        DiagnosticLogStore.shared.record(.queue, .queue, .reorder)
        if hasStartedPlayback {
            queue.shuffle()
        } else {
            queue = PlayQueue(items: queue.items.shuffled(), startIndex: queue.currentIndex)
        }
    }

    @discardableResult
    public func playNext() -> MediaItem? {
        guard !isServerOwned else { return nil }
        DiagnosticLogStore.shared.record(.queue, .playback, .next)
        guard let item = queue.moveNext() else { return nil }
        upNextState = .idle
        onPlayItem?(item)
        return item
    }

    @discardableResult
    public func playPrevious() -> MediaItem? {
        guard !isServerOwned else { return nil }
        DiagnosticLogStore.shared.record(.queue, .playback, .previous)
        guard let item = queue.movePrevious() else { return nil }
        upNextState = .idle
        onPlayItem?(item)
        return item
    }

    @discardableResult
    public func jump(to index: Int) -> MediaItem? {
        guard !isServerOwned else { return nil }
        DiagnosticLogStore.shared.record(.queue, .playback, .select)
        guard queue.items.indices.contains(index) else { return nil }
        let item: MediaItem
        if !hasStartedPlayback {
            item = queue.items[index]
            queue = PlayQueue(items: queue.items, startIndex: index)
        } else {
            guard let selected = queue.jump(to: index) else { return nil }
            item = selected
        }
        hasStartedPlayback = true
        playbackHasEnded = false
        upNextState = .idle
        onPlayItem?(item)
        return item
    }

    public func toggleQueueSheet() {
        DiagnosticLogStore.shared.record(.queue, .screen, .toggle)
        isQueueSheetPresented.toggle()
    }
}
