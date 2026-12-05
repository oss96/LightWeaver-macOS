import Foundation

/// The ordered playback queue. One of these lives on the app's session model; starting a
/// non-queue playback clears it.
///
/// Pure state, and a value type — the Windows original is a class that raises a `Changed`
/// event on every mutation, which every consumer used only to re-read the queue. Mutating a
/// value is already that notification for SwiftUI, so the event has no port; what it
/// guaranteed (nobody observes a half-applied mutation) value semantics give for free.
///
/// Playback itself is driven by the player reacting to these transitions, never by the queue.
public struct PlayQueue: Equatable, Sendable {
    public private(set) var items: [MediaItem]
    /// Index into ``items``, or -1 when the queue is empty.
    public private(set) var currentIndex: Int

    public init(items: [MediaItem] = [], startIndex: Int = -1) {
        self.items = items
        if items.isEmpty {
            self.currentIndex = -1
        } else if startIndex >= 0 {
            self.currentIndex = min(startIndex, items.count - 1)
        } else {
            self.currentIndex = -1
        }
    }

    public var isActive: Bool {
        !items.isEmpty
    }

    public var isEmpty: Bool {
        items.isEmpty
    }

    public var count: Int {
        items.count
    }

    public var current: MediaItem? {
        items.indices.contains(currentIndex) ? items[currentIndex] : nil
    }

    /// The entry that would play next, without moving onto it.
    public var next: MediaItem? {
        items.indices.contains(currentIndex + 1) && currentIndex >= 0
            ? items[currentIndex + 1]
            : nil
    }

    public var previous: MediaItem? {
        currentIndex > 0 ? items[currentIndex - 1] : nil
    }

    /// Replaces the queue. An out-of-range start index is clamped rather than rejected — the
    /// caller derived it from a list that may have changed under it, and starting playback at
    /// the nearest entry beats not starting.
    public mutating func set(_ items: [MediaItem], startIndex: Int = 0) {
        self.items = items
        currentIndex = items.isEmpty ? -1 : min(max(startIndex, 0), items.count - 1)
    }

    public mutating func clear() {
        items = []
        currentIndex = -1
    }

    /// Advances one entry and returns what to play, or nil at the end of the queue.
    public mutating func moveNext() -> MediaItem? {
        guard next != nil else { return nil }
        currentIndex += 1
        return current
    }

    public mutating func movePrevious() -> MediaItem? {
        guard previous != nil else { return nil }
        currentIndex -= 1
        return current
    }

    /// Jumps to an entry. Nil when the index is out of range or already current, so a caller
    /// can treat a non-nil result as "start playing this".
    public mutating func jump(to index: Int) -> MediaItem? {
        guard items.indices.contains(index), index != currentIndex else { return nil }
        currentIndex = index
        return current
    }

    /// Advances onto `item` if it is the next entry.
    ///
    /// This is the auto-advance hook: end-of-file advancement and an Up Next click both
    /// arrive as "play this item", and both have to move the queue's cursor rather than
    /// leaving it pointing at the episode that just finished. False means the item was not
    /// the queue's next entry, and the caller is starting a playback outside the queue.
    public mutating func advance(to item: MediaItem) -> Bool {
        guard next?.id == item.id else { return false }
        currentIndex += 1
        return true
    }

    /// Appends an item to the end of the queue.
    public mutating func enqueue(_ item: MediaItem) {
        items.append(item)
        if currentIndex == -1 {
            currentIndex = 0
        }
    }

    /// Inserts an item immediately after the current item, so it plays next.
    public mutating func enqueueNext(_ item: MediaItem) {
        guard !items.isEmpty else {
            set([item], startIndex: 0)
            return
        }
        let insertIndex = min(currentIndex + 1, items.count)
        items.insert(item, at: insertIndex)
    }

    /// Moves an item from `sourceIndex` to `destinationIndex`, keeping `currentIndex`
    /// synchronized with the currently playing item.
    public mutating func move(from sourceIndex: Int, to destinationIndex: Int) {
        guard items.indices.contains(sourceIndex),
              items.indices.contains(destinationIndex),
              sourceIndex != destinationIndex
        else { return }

        let item = items.remove(at: sourceIndex)
        items.insert(item, at: destinationIndex)

        if currentIndex == sourceIndex {
            currentIndex = destinationIndex
        } else if sourceIndex < currentIndex && destinationIndex >= currentIndex {
            currentIndex -= 1
        } else if sourceIndex > currentIndex && destinationIndex <= currentIndex {
            currentIndex += 1
        }
    }

    /// Shuffles upcoming items after the currently playing item, or all items if playback
    /// has not started.
    public mutating func shuffle() {
        guard items.count > 1 else { return }
        if currentIndex < 0 {
            items.shuffle()
        } else if currentIndex + 1 < items.count {
            let prefix = Array(items[...currentIndex])
            var suffix = Array(items[(currentIndex + 1)...])
            suffix.shuffle()
            items = prefix + suffix
        }
    }

    /// Removes an entry. The playing row cannot be removed — the queue must never end up
    /// with a cursor pointing at something other than what is on screen.
    public mutating func remove(at index: Int) {
        guard items.indices.contains(index), index != currentIndex else { return }
        items.remove(at: index)
        if index < currentIndex {
            currentIndex -= 1
        }
    }
}
