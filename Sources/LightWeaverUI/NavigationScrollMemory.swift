import SwiftUI

/// The scroll offset slot of one navigation frame, handed to its page through the environment.
@MainActor
struct NavigationScrollMemory {
    let frameID: UUID
    let isActive: Bool
    let navigation: ApplicationNavigationModel

    var savedOffset: CGPoint? {
        navigation.scrollOffset(for: frameID)
    }

    func record(_ offset: CGPoint) {
        navigation.recordScrollOffset(offset, for: frameID)
    }
}

extension EnvironmentValues {
    @Entry var navigationScrollMemory: NavigationScrollMemory?
}

extension View {
    /// Remembers this page's scroll offset and restores it when the page is rebuilt or shown again.
    func restoresNavigationScrollOffset() -> some View {
        modifier(NavigationScrollRestoration())
    }
}

private struct NavigationScrollRestoration: ViewModifier {
    @Environment(\.navigationScrollMemory) private var memory
    @State private var position = ScrollPosition()
    @State private var pendingOffset: CGPoint?

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: ScrollSample.self) { geometry in
                ScrollSample(
                    offset: geometry.contentOffset,
                    maximumY: max(0, geometry.contentSize.height - geometry.containerSize.height)
                )
            } action: { previous, sample in
                guard let memory, memory.isActive, sample != previous else { return }
                if sample.isScrolledBack(from: previous) { pendingOffset = nil }
                if let pendingOffset {
                    restore(pendingOffset, within: sample)
                } else {
                    memory.record(sample.offset)
                }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { pendingOffset = nil }
            }
            .onAppear(perform: beginRestoring)
            .onChange(of: memory?.isActive) { _, isActive in
                if isActive == true { beginRestoring() }
            }
    }

    private func beginRestoring() {
        guard let memory, memory.isActive, let saved = memory.savedOffset, saved.y > 0 else {
            return
        }
        pendingOffset = saved
        position.scrollTo(point: saved)
    }

    private func restore(_ target: CGPoint, within sample: ScrollSample) {
        if sample.maximumY >= target.y {
            position.scrollTo(point: target)
            pendingOffset = nil
        } else if sample.offset.y < sample.maximumY {
            position.scrollTo(point: CGPoint(x: target.x, y: sample.maximumY))
        }
    }
}

private struct ScrollSample: Equatable {
    let offset: CGPoint
    let maximumY: CGFloat

    func isScrolledBack(from previous: ScrollSample) -> Bool {
        offset.y < previous.offset.y - 0.5 && maximumY >= previous.maximumY
    }
}
