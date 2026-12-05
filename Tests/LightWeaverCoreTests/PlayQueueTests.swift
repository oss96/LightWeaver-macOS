import Foundation
import JellyfinAPI
import Testing

@testable import LightWeaverCore

@Suite("Play queue transitions")
struct PlayQueueTests {
    private func episodes(_ count: Int) -> [MediaItem] {
        (1...count).map {
            MediaItem(
                id: "e\($0)",
                name: "Episode \($0)",
                type: .episode,
                indexNumber: $0,
                parentIndexNumber: 1
            )
        }
    }

    private func queue(_ count: Int, startIndex: Int = 0) -> PlayQueue {
        var queue = PlayQueue()
        queue.set(episodes(count), startIndex: startIndex)
        return queue
    }

    @Test("A fresh queue is inactive and points at nothing")
    func startsEmpty() {
        let queue = PlayQueue()
        #expect(!queue.isActive)
        #expect(queue.isEmpty)
        #expect(queue.items.isEmpty)
        #expect(queue.currentIndex == -1)
        #expect(queue.current == nil)
        #expect(queue.next == nil)
        #expect(queue.previous == nil)
    }

    @Test("Setting the queue selects the start index and reports the neighbours")
    func setSelectsTheStartIndex() {
        let queue = queue(5, startIndex: 2)
        #expect(queue.isActive)
        #expect(!queue.isEmpty)
        #expect(queue.count == 5)
        #expect(queue.current?.id == "e3")
        #expect(queue.next?.id == "e4")
        #expect(queue.previous?.id == "e2")
    }

    @Test("An out-of-range start index is clamped, so playback still starts")
    func setClampsTheStartIndex() {
        #expect(queue(3, startIndex: 9).current?.id == "e3")
        #expect(queue(3, startIndex: -4).current?.id == "e1")
    }

    @Test("Setting an empty list empties the queue rather than leaving a stale cursor")
    func setEmptyListResetsTheCursor() {
        var queue = queue(3, startIndex: 1)
        queue.set([])
        #expect(!queue.isActive)
        #expect(queue.currentIndex == -1)
        #expect(queue.current == nil)
    }

    @Test("Clearing empties the queue")
    func clear() {
        var queue = queue(3)
        queue.clear()
        #expect(!queue.isActive)
        #expect(queue.currentIndex == -1)
    }

    @Test("Stepping forward walks the queue and stops at the end")
    func moveNextStopsAtTheEnd() {
        var queue = queue(2)
        let second = queue.moveNext()
        #expect(second?.id == "e2")
        #expect(queue.currentIndex == 1)
        // At the end there is nothing to play, and the cursor must not run off the list.
        let pastTheEnd = queue.moveNext()
        #expect(pastTheEnd == nil)
        #expect(queue.currentIndex == 1)
    }

    @Test("Stepping back walks the queue and stops at the start")
    func movePreviousStopsAtTheStart() {
        var queue = queue(3, startIndex: 1)
        let first = queue.movePrevious()
        #expect(first?.id == "e1")
        let beforeTheStart = queue.movePrevious()
        #expect(beforeTheStart == nil)
        #expect(queue.currentIndex == 0)
    }

    @Test("A jump to a different entry plays it; a jump to nowhere is a no-op")
    func jump() {
        var queue = queue(4)
        let jumped = queue.jump(to: 3)
        #expect(jumped?.id == "e4")
        // Already current: nil, so a caller never restarts what is already playing.
        let again = queue.jump(to: 3)
        let past = queue.jump(to: 9)
        let negative = queue.jump(to: -1)
        #expect(again == nil)
        #expect(past == nil)
        #expect(negative == nil)
        #expect(queue.currentIndex == 3)
    }

    @Test("Auto-advance moves the cursor onto the next entry, and only that one")
    func advanceOntoTheNextEntry() {
        var queue = queue(3)
        let items = episodes(3)
        let advanced = queue.advance(to: items[1])
        #expect(advanced)
        #expect(queue.currentIndex == 1)
        #expect(queue.current?.id == "e2")

        // Not the next entry: the queue stays put and the caller knows this playback is
        // outside the queue.
        let backwards = queue.advance(to: items[0])
        let sameAgain = queue.advance(to: items[1])
        #expect(!backwards)
        #expect(!sameAgain)
        #expect(queue.currentIndex == 1)
    }

    @Test("Advancing past the end of the queue fails rather than moving the cursor")
    func advanceAtTheEnd() {
        var queue = queue(1)
        let advanced = queue.advance(to: episodes(2)[1])
        #expect(!advanced)
        #expect(queue.currentIndex == 0)
    }

    @Test("Removing an entry before the cursor keeps the same item playing")
    func removeBeforeTheCursor() {
        var queue = queue(4, startIndex: 2)
        #expect(queue.current?.id == "e3")
        queue.remove(at: 0)
        #expect(queue.count == 3)
        #expect(queue.current?.id == "e3")
        #expect(queue.currentIndex == 1)
    }

    @Test("Removing an entry after the cursor leaves the cursor alone")
    func removeAfterTheCursor() {
        var queue = queue(4, startIndex: 1)
        queue.remove(at: 3)
        #expect(queue.count == 3)
        #expect(queue.currentIndex == 1)
        #expect(queue.current?.id == "e2")
    }

    @Test("The playing row cannot be removed, and neither can one that is not there")
    func removeIgnoresTheCurrentRow() {
        var queue = queue(3, startIndex: 1)
        queue.remove(at: 1)
        queue.remove(at: 7)
        queue.remove(at: -1)
        #expect(queue.count == 3)
        #expect(queue.current?.id == "e2")
    }

    @Test("Enqueue appends to queue and handles empty queue initialization")
    func enqueueItems() {
        var emptyQueue = PlayQueue()
        let ep1 = episodes(1)[0]
        emptyQueue.enqueue(ep1)
        #expect(emptyQueue.count == 1)
        #expect(emptyQueue.currentIndex == 0)
        #expect(emptyQueue.current?.id == "e1")

        var activeQueue = queue(2, startIndex: 0)
        let ep3 = episodes(3)[2]
        activeQueue.enqueue(ep3)
        #expect(activeQueue.count == 3)
        #expect(activeQueue.items[2].id == "e3")
        #expect(activeQueue.currentIndex == 0)
    }

    @Test("EnqueueNext inserts immediately after current playing item")
    func enqueueNextInsertsAfterCurrent() {
        var activeQueue = queue(3, startIndex: 1) // current is e2
        let extra = MediaItem(id: "extra", name: "Special", type: .episode)
        activeQueue.enqueueNext(extra)
        #expect(activeQueue.count == 4)
        #expect(activeQueue.currentIndex == 1)
        #expect(activeQueue.current?.id == "e2")
        #expect(activeQueue.next?.id == "extra")
        #expect(activeQueue.items[2].id == "extra")
        #expect(activeQueue.items[3].id == "e3")
    }

    @Test("Move reorders items and tracks current index")
    func moveReordersAndTracksCurrent() {
        var testQueue = queue(5, startIndex: 2) // current is e3 at index 2
        // Move item 0 to 4 (moving past current index shifts current down by 1)
        testQueue.move(from: 0, to: 4)
        #expect(testQueue.current?.id == "e3")
        #expect(testQueue.currentIndex == 1)

        // Move current item itself
        testQueue.move(from: 1, to: 3)
        #expect(testQueue.current?.id == "e3")
        #expect(testQueue.currentIndex == 3)

        // Move item 4 to 0 (moving before current shifts current up by 1)
        testQueue.move(from: 4, to: 0)
        #expect(testQueue.current?.id == "e3")
        #expect(testQueue.currentIndex == 4)
    }

    @Test("Shuffle keeps already played and current items fixed")
    func shufflePreservesCurrent() {
        var testQueue = queue(10, startIndex: 3) // current is e4
        let currentItem = testQueue.current
        let playedItems = Array(testQueue.items[0...3])
        testQueue.shuffle()
        #expect(testQueue.current?.id == currentItem?.id)
        #expect(Array(testQueue.items[0...3]) == playedItems)
        #expect(testQueue.count == 10)
    }
}
