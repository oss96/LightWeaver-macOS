import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Skip segment decoding")
struct SkipSegmentDecodingTests {
    private static let emptyNativeResponse = Data(
        #"{"Items":[],"TotalRecordCount":0,"StartIndex":0}"#.utf8
    )

    private static func nativeEntry(_ type: String, _ bounds: String) -> String {
        let ids = #""Id":"0c9a1a4e-1111-4f2b-9d44-000000000001","#
            + #""ItemId":"6330317006c6789bb4bcb08ec79b8546""#
        return "{\(ids),\"Type\":\"\(type)\",\(bounds)}"
    }

    private static let nativeResponse = Data(
        [
            nativeEntry("Intro", #""StartTicks":900060000,"EndTicks":1780100000"#),
            nativeEntry("Recap", #""StartTicks":10000000,"EndTicks":600000000"#),
            nativeEntry("Outro", #""StartTicks":13390000000,"EndTicks":14520760000"#),
            nativeEntry("Commercial", #""StartTicks":1,"EndTicks":2"#),
            nativeEntry("Intro", #""StartTicks":5"#),
        ]
        .joined(separator: ",")
        .wrapped(in: #"{"Items":["#, #"],"TotalRecordCount":5,"StartIndex":0}"#)
        .utf8
    )

    private static let pluginResponse = Data(
        """
        {"Introduction":{"Valid":true,"IntroStart":90.006,"IntroEnd":178.01,\
        "ShowSkipPromptAt":85.006,"HideSkipPromptAt":100.006},\
        "Credits":{"Valid":true,"IntroStart":1339.0,"IntroEnd":1452.0,\
        "ShowSkipPromptAt":0,"HideSkipPromptAt":0}}
        """.utf8
    )

    private static let observedChapters = [
        MediaChapter(name: "Prologue", startTicks: 0),
        MediaChapter(name: "Intro", startTicks: 900_060_000),
        MediaChapter(name: "Part 1", startTicks: 1_780_100_000),
        MediaChapter(name: "Credits", startTicks: 13_390_000_000),
    ]

    @Test("The empty native response the server returns for an unmarked episode yields nothing")
    func nativeEmpty() {
        #expect(SkipSegmentDecoding.native(Self.emptyNativeResponse).isEmpty)
    }

    @Test("Native segments map Intro, Outro and Recap and drop other or unbounded entries")
    func nativeMapping() {
        let segments = SkipSegmentDecoding.native(Self.nativeResponse)
        #expect(segments == [
            SkipSegment(kind: .intro, startSeconds: 90.006, endSeconds: 178.01),
            SkipSegment(kind: .recap, startSeconds: 1, endSeconds: 60),
            SkipSegment(kind: .credits, startSeconds: 1339, endSeconds: 1452.076),
        ])
    }

    @Test("Native segments prompt for their whole span")
    func nativePromptWindowIsTheSegment() throws {
        let segment = try #require(SkipSegmentDecoding.native(Self.nativeResponse).first)
        #expect(segment.promptStartSeconds == segment.startSeconds)
        #expect(segment.promptEndSeconds == segment.endSeconds)
    }

    @Test("Undecodable native payloads collapse to nothing")
    func nativeGarbage() {
        #expect(SkipSegmentDecoding.native(Data("<html>".utf8)).isEmpty)
        #expect(SkipSegmentDecoding.native(Data(#"{"Items":"nope"}"#.utf8)).isEmpty)
        #expect(SkipSegmentDecoding.native(Data()).isEmpty)
    }

    @Test("Plugin segments keep their prompt windows and are ordered by start")
    func pluginMapping() {
        let segments = SkipSegmentDecoding.introSkipperPlugin(Self.pluginResponse)
        #expect(segments == [
            SkipSegment(
                kind: .intro,
                startSeconds: 90.006,
                endSeconds: 178.01,
                promptStartSeconds: 85.006,
                promptEndSeconds: 100.006
            ),
            SkipSegment(kind: .credits, startSeconds: 1339, endSeconds: 1452),
        ])
    }

    @Test("Plugin entries that are empty, unknown or malformed are ignored")
    func pluginRejects() {
        let payload = Data(
            """
            {"Introduction":{"IntroStart":50,"IntroEnd":50},\
            "Recap":{"IntroStart":1,"IntroEnd":9},"Credits":"x"}
            """.utf8
        )
        #expect(SkipSegmentDecoding.introSkipperPlugin(payload).isEmpty)
        #expect(SkipSegmentDecoding.introSkipperPlugin(Data("[]".utf8)).isEmpty)
        #expect(SkipSegmentDecoding.introSkipperPlugin(Data("nope".utf8)).isEmpty)
    }

    @Test("Chapters named Intro or Credits end at the next chapter or the runtime")
    func chapterMapping() {
        let segments = SkipSegmentDecoding.chapters(
            Self.observedChapters,
            runtimeTicks: 14_520_760_000
        )
        #expect(segments == [
            SkipSegment(kind: .intro, startSeconds: 90.006, endSeconds: 178.01),
            SkipSegment(kind: .credits, startSeconds: 1339, endSeconds: 1452.076),
        ])
    }

    @Test("Chapter names match case-insensitively after trimming, and only the known spellings")
    func chapterNames() {
        let chapters = [
            MediaChapter(name: "  INTRODUCTION ", startTicks: 0),
            MediaChapter(name: "Opening Credits", startTicks: 100_000_000),
            MediaChapter(name: "end credits", startTicks: 200_000_000),
            MediaChapter(name: nil, startTicks: 300_000_000),
        ]
        let segments = SkipSegmentDecoding.chapters(chapters, runtimeTicks: 400_000_000)
        #expect(segments == [
            SkipSegment(kind: .intro, startSeconds: 0, endSeconds: 10),
            SkipSegment(kind: .credits, startSeconds: 20, endSeconds: 30),
        ])
    }

    @Test("Chapters without a runtime or without chapters yield nothing")
    func chapterPreconditions() {
        #expect(SkipSegmentDecoding.chapters(Self.observedChapters, runtimeTicks: nil).isEmpty)
        #expect(SkipSegmentDecoding.chapters([], runtimeTicks: 100).isEmpty)
    }

    @Test("Labels name the segment kind")
    func labels() {
        #expect(SkipSegment(kind: .intro, startSeconds: 0, endSeconds: 1).label == "Skip Intro")
        #expect(SkipSegment(kind: .credits, startSeconds: 0, endSeconds: 1).label == "Skip Credits")
        #expect(SkipSegment(kind: .recap, startSeconds: 0, endSeconds: 1).label == "Skip Recap")
    }
}

@Suite("Skip segment source order")
struct SkipSegmentResolverTests {
    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var names: [String] = []

        func record(_ name: String) {
            lock.withLock { names.append(name) }
        }

        var recorded: [String] {
            lock.withLock { names }
        }
    }

    private static let native = [SkipSegment(kind: .intro, startSeconds: 1, endSeconds: 2)]
    private static let plugin = [SkipSegment(kind: .intro, startSeconds: 3, endSeconds: 4)]
    private static let chapters = [SkipSegment(kind: .intro, startSeconds: 5, endSeconds: 6)]

    private func resolve(
        isEpisode: Bool,
        native: [SkipSegment],
        plugin: [SkipSegment],
        chapters: [SkipSegment]
    ) async -> (segments: [SkipSegment], calls: [String]) {
        let calls = Calls()
        let segments = await SkipSegmentResolver.resolve(
            isEpisode: isEpisode,
            native: { calls.record("native"); return native },
            plugin: { calls.record("plugin"); return plugin },
            chapters: { calls.record("chapters"); return chapters }
        )
        return (segments, calls.recorded)
    }

    @Test("Native segments win and later sources are never asked")
    func nativeWins() async {
        let result = await resolve(
            isEpisode: true, native: Self.native, plugin: Self.plugin, chapters: Self.chapters
        )
        #expect(result.segments == Self.native)
        #expect(result.calls == ["native"])
    }

    @Test("The plugin is next for an episode")
    func pluginSecond() async {
        let result = await resolve(
            isEpisode: true, native: [], plugin: Self.plugin, chapters: Self.chapters
        )
        #expect(result.segments == Self.plugin)
        #expect(result.calls == ["native", "plugin"])
    }

    @Test("A movie skips the episode-only plugin endpoint")
    func moviesSkipThePlugin() async {
        let result = await resolve(
            isEpisode: false, native: [], plugin: Self.plugin, chapters: Self.chapters
        )
        #expect(result.segments == Self.chapters)
        #expect(result.calls == ["native", "chapters"])
    }

    @Test("Chapters are the last resort, and nothing found is an empty list")
    func chaptersLast() async {
        let found = await resolve(isEpisode: true, native: [], plugin: [], chapters: Self.chapters)
        #expect(found.segments == Self.chapters)
        #expect(found.calls == ["native", "plugin", "chapters"])

        let none = await resolve(isEpisode: true, native: [], plugin: [], chapters: [])
        #expect(none.segments.isEmpty)
    }
}

@Suite("Skip segment planner")
struct SkipSegmentPlannerTests {
    private static let intro = SkipSegment(kind: .intro, startSeconds: 90, endSeconds: 178)
    private static let credits = SkipSegment(kind: .credits, startSeconds: 1339, endSeconds: 1452)

    private func planner(
        intro: Bool = true,
        credits: Bool = true,
        segments: [SkipSegment] = [intro, credits]
    ) -> SkipSegmentPlanner {
        var planner = SkipSegmentPlanner(autoSkipIntro: intro, autoSkipCredits: credits)
        planner.load(segments)
        return planner
    }

    @Test("Entering an intro seeks to its end")
    func skipsOnEntry() {
        var planner = planner()
        let step = planner.step(position: 90.5, hasNextItem: false)
        #expect(step.active == Self.intro)
        #expect(step.seekTarget == 178)
    }

    @Test("Before and after a segment nothing is active and nothing is skipped")
    func outsideSegments() {
        var planner = planner()
        let idle = SkipSegmentPlanner.Step(active: nil, seekTarget: nil)
        #expect(planner.step(position: 10, hasNextItem: false) == idle)
        #expect(planner.step(position: 178, hasNextItem: false) == idle)
    }

    @Test("A segment auto-skips once, so seeking back into it only shows the button")
    func onlyOncePerSegment() {
        var planner = planner()
        #expect(planner.step(position: 91, hasNextItem: false).seekTarget == 178)
        let again = planner.step(position: 120, hasNextItem: false)
        #expect(again.active == Self.intro)
        #expect(again.seekTarget == nil)
    }

    @Test("With the setting off the segment is active but never skipped")
    func settingOff() {
        var planner = planner(intro: false)
        let step = planner.step(position: 100, hasNextItem: false)
        #expect(step.active == Self.intro)
        #expect(step.seekTarget == nil)
    }

    @Test("Enabling the setting later still skips a segment that was passed over")
    func settingEnabledMidway() {
        var planner = planner(intro: false)
        #expect(planner.step(position: 100, hasNextItem: false).seekTarget == nil)
        planner.autoSkipIntro = true
        #expect(planner.step(position: 101, hasNextItem: false).seekTarget == 178)
    }

    @Test("Recaps follow the intro setting")
    func recapFollowsIntroSetting() {
        let recap = SkipSegment(kind: .recap, startSeconds: 0, endSeconds: 60)
        var on = planner(intro: true, credits: false, segments: [recap])
        #expect(on.step(position: 1, hasNextItem: false).seekTarget == 60)
        var off = planner(intro: false, credits: true, segments: [recap])
        #expect(off.step(position: 1, hasNextItem: false).seekTarget == nil)
    }

    @Test("Credits follow their own setting")
    func creditsSetting() {
        var on = planner(intro: false, credits: true)
        #expect(on.step(position: 1340, hasNextItem: false).seekTarget == 1452)
        var off = planner(intro: true, credits: false)
        #expect(off.step(position: 1340, hasNextItem: false).seekTarget == nil)
    }

    @Test("A next item owns the credits window, so credits are not skipped past its countdown")
    func nextItemSuppressesCredits() {
        var planner = planner()
        let held = planner.step(position: 1340, hasNextItem: true)
        #expect(held.active == Self.credits)
        #expect(held.seekTarget == nil)
        #expect(planner.step(position: 1341, hasNextItem: false).seekTarget == 1452)
    }

    @Test("A next item does not stop intros from being skipped")
    func nextItemLeavesIntrosAlone() {
        var planner = planner()
        #expect(planner.step(position: 100, hasNextItem: true).seekTarget == 178)
    }

    @Test("Within the last second of a segment there is nothing left to skip")
    func lastSecondIsNotSkipped() {
        var planner = planner()
        #expect(planner.step(position: 177.5, hasNextItem: false).seekTarget == nil)
        #expect(planner.step(position: 176.9, hasNextItem: false).seekTarget == 178)
    }

    @Test("A plugin prompt window shows the button early but skips only from the segment start")
    func promptWindowPrecedesStart() {
        let segment = SkipSegment(
            kind: .intro,
            startSeconds: 90,
            endSeconds: 178,
            promptStartSeconds: 85,
            promptEndSeconds: 100
        )
        var planner = planner(segments: [segment])
        let early = planner.step(position: 86, hasNextItem: false)
        #expect(early.active == segment)
        #expect(early.seekTarget == nil)
        #expect(planner.step(position: 90, hasNextItem: false).seekTarget == 178)
        #expect(planner.step(position: 101, hasNextItem: false).active == nil)
    }

    @Test("Loading new segments forgets what was already skipped")
    func loadResets() {
        var planner = planner()
        #expect(planner.step(position: 100, hasNextItem: false).seekTarget == 178)
        planner.load([Self.intro])
        #expect(planner.step(position: 100, hasNextItem: false).seekTarget == 178)
    }

    @Test("The first segment whose prompt window holds the position is the active one")
    func firstMatchWins() {
        let first = SkipSegment(kind: .recap, startSeconds: 0, endSeconds: 100)
        let second = SkipSegment(kind: .intro, startSeconds: 50, endSeconds: 150)
        var planner = planner(intro: false, segments: [first, second])
        #expect(planner.step(position: 60, hasNextItem: false).active == first)
    }
}

private extension String {
    func wrapped(in prefix: String, _ suffix: String) -> String {
        prefix + self + suffix
    }
}
