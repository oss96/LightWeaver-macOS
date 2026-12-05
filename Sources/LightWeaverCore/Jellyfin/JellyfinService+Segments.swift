import Foundation

extension JellyfinService {
    public func skipSegments(for item: MediaItem) async -> [SkipSegment] {
        await SkipSegmentResolver.resolve(
            isEpisode: item.type == .episode,
            native: { await nativeSkipSegments(itemID: item.id) },
            plugin: { await introSkipperSkipSegments(itemID: item.id) },
            chapters: {
                let full = await itemWithChapters(item)
                return SkipSegmentDecoding.chapters(full.chapters, runtimeTicks: full.runtimeTicks)
            }
        )
    }

    private func nativeSkipSegments(itemID: String) async -> [SkipSegment] {
        let query = SkipSegmentDecoding.nativeSegmentTypes.map {
            ("IncludeSegmentTypes", Optional($0))
        }
        guard let data = await raw(path: "/MediaSegments/\(itemID)", query: query) else {
            return []
        }
        return SkipSegmentDecoding.native(data)
    }

    private func introSkipperSkipSegments(itemID: String) async -> [SkipSegment] {
        guard let data = await raw(path: "/Episode/\(itemID)/IntroSkipperSegments") else {
            return []
        }
        return SkipSegmentDecoding.introSkipperPlugin(data)
    }

    private func itemWithChapters(_ item: MediaItem) async -> MediaItem {
        if !item.chapters.isEmpty { return item }
        return (try? await self.item(itemID: item.id)) ?? item
    }
}
