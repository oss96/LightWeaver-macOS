import Foundation

public struct SkipSegmentPlanner: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        public let active: SkipSegment?
        public let seekTarget: Double?
    }

    public private(set) var segments: [SkipSegment] = []
    public var autoSkipIntro: Bool
    public var autoSkipCredits: Bool

    private var autoSkipped: Set<Int> = []

    public init(autoSkipIntro: Bool = false, autoSkipCredits: Bool = false) {
        self.autoSkipIntro = autoSkipIntro
        self.autoSkipCredits = autoSkipCredits
    }

    public mutating func load(_ segments: [SkipSegment]) {
        self.segments = segments
        autoSkipped.removeAll()
    }

    public mutating func step(position: Double, hasNextItem: Bool) -> Step {
        guard let index = segments.firstIndex(where: {
            position >= $0.promptStartSeconds && position < $0.promptEndSeconds
        }) else {
            return Step(active: nil, seekTarget: nil)
        }
        let active = segments[index]
        if position >= active.startSeconds,
           position < active.endSeconds - 1,
           shouldAutoSkip(active.kind, hasNextItem: hasNextItem),
           autoSkipped.insert(index).inserted {
            return Step(active: active, seekTarget: active.endSeconds)
        }
        return Step(active: active, seekTarget: nil)
    }

    private func shouldAutoSkip(_ kind: SkipSegmentKind, hasNextItem: Bool) -> Bool {
        switch kind {
        case .credits: autoSkipCredits && !hasNextItem
        case .intro, .recap: autoSkipIntro
        }
    }
}
