extension PlayerOsdModel {
    public var hasChapters: Bool {
        !chapters.isEmpty
    }

    /// Where each chapter after the first starts, as fractions of the duration, ascending.
    public var chapterFractions: [Double] {
        guard duration > 0 else { return [] }
        return chapters
            .map { $0.timeSeconds / duration }
            .filter { $0 > 0.001 && $0 < 0.999 }
            .sorted()
    }

    /// How much of the item the demuxer has buffered, from 0 to 1.
    public var bufferedFraction: Double {
        guard duration > 0, bufferedUntil > 0 else { return 0 }
        return min(1, max(0, bufferedUntil / duration))
    }

    /// The title of the chapter playing at `seconds`, when it has one.
    public func chapterTitle(atSeconds seconds: Double) -> String? {
        chapters.last { $0.timeSeconds <= seconds }?.title.flatMap { $0.isEmpty ? nil : $0 }
    }

    public func nextChapter() {
        guard let next = chapters.first(where: { $0.timeSeconds > displayedPosition + 0.5 }) else {
            return
        }
        jump(to: next)
    }

    /// Goes to the start of the current chapter, or the previous one when already near it.
    public func previousChapter() {
        let earlier = chapters.filter { $0.timeSeconds < displayedPosition - 2 }
        guard let target = earlier.last ?? chapters.first else { return }
        jump(to: target)
    }
}
