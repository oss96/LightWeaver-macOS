import Foundation
import JellyfinAPI
import Testing

@testable import LightWeaverCore

@Suite("Media source projections")
struct MediaSourceProjectionTests {
    /// Info fields keyed by label. Labels are unique by construction — the projection
    /// numbers repeats "Audio 2", "Video 2" — so a collision would itself be the bug.
    private static func byLabel(_ fields: [MediaInfoField]) -> [String: String] {
        Dictionary(fields.map { ($0.label, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    private func videoStream() -> MediaStream {
        var stream = MediaStream()
        stream.type = .video
        stream.index = 0
        stream.codec = "hevc"
        stream.profile = "Main 10"
        stream.width = 3840
        stream.height = 2160
        stream.realFrameRate = 23.976
        stream.videoRangeType = .hdr10
        stream.bitRate = 62_500_000
        stream.isDefault = true
        return stream
    }

    private func audioStream(index: Int, language: String, isDefault: Bool = false) -> MediaStream {
        var stream = MediaStream()
        stream.type = .audio
        stream.index = index
        stream.codec = "truehd"
        stream.profile = "TrueHD + Dolby Atmos"
        stream.channelLayout = "7.1"
        stream.channels = 8
        stream.language = language
        stream.bitRate = 4_500_000
        stream.isDefault = isDefault
        return stream
    }

    private func subtitleStream(index: Int, external: Bool) -> MediaStream {
        var stream = MediaStream()
        stream.type = .subtitle
        stream.index = index
        stream.codec = external ? "subrip" : "pgssub"
        stream.language = "eng"
        stream.isExternal = external
        return stream
    }

    private func source(streams: [MediaStream]) -> MediaSourceInfo {
        var source = MediaSourceInfo()
        source.id = "src1"
        source.container = "mkv"
        source.size = 2 * 1_073_741_824
        source.bitrate = 68_000_000
        source.runTimeTicks = 72_000_000_000
        source.mediaStreams = streams
        return source
    }

    @Test("The info panel lists the container, the size and one line per stream")
    func infoFields() {
        let fields = MediaSourceProjection.infoFields(
            for: source(streams: [
                videoStream(),
                audioStream(index: 1, language: "eng"),
                audioStream(index: 2, language: "ger"),
                subtitleStream(index: 3, external: true),
            ])
        )
        let byLabel = Self.byLabel(fields)
        #expect(byLabel["Container"] == "MKV")
        // Invariant decimals: never "2,00 GB", whatever the OS locale is set to.
        #expect(byLabel["Size"] == "2.00 GB")
        #expect(byLabel["Total bitrate"] == "68 Mbps")
        #expect(byLabel["Video"] == "HEVC Main 10 · 3840x2160 · 23.976 fps · HDR10 · 62.5 Mbps")
        #expect(byLabel["Audio"] == "TRUEHD · 7.1 · (eng) · 4500 kbps")
        #expect(byLabel["Audio 2"] == "TRUEHD · 7.1 · (ger) · 4500 kbps")
        #expect(byLabel["Subtitles"] == "eng (external)")
    }

    @Test("An external stream takes ordinal -1 and does not advance the embedded ordinals")
    func streamOrdinalsSkipExternals() throws {
        let streams = MediaSourceProjection.streams(
            for: source(streams: [
                videoStream(),
                audioStream(index: 1, language: "eng", isDefault: true),
                audioStream(index: 2, language: "ger"),
                subtitleStream(index: 3, external: true),
                subtitleStream(index: 4, external: false),
                subtitleStream(index: 5, external: false),
            ])
        )
        let projection = try #require(streams)
        #expect(projection.sourceID == "src1")
        #expect(projection.video.map(\.typeOrdinal) == [0])
        #expect(projection.audio.map(\.typeOrdinal) == [0, 1])
        // The external sub sits between embedded ones: mpv's per-type track ids must stay 0,1.
        #expect(projection.subtitles.map(\.index) == [3, 4, 5])
        #expect(projection.subtitles.map(\.typeOrdinal) == [-1, 0, 1])
        #expect(projection.subtitles[0].isExternal)
        #expect(projection.audio[0].isDefault)
    }

    @Test("The detail summary carries resolution, aspect, codec, range and an audio badge")
    func streamSummary() throws {
        let projection = try #require(
            MediaSourceProjection.streams(
                for: source(streams: [videoStream(), audioStream(index: 1, language: "eng")])
            )
        )
        let byLabel = Self.byLabel(projection.summary)
        #expect(byLabel["Resolution"] == "3840x2160")
        #expect(byLabel["Aspect"] == "1.78:1")
        #expect(byLabel["Codec"] == "HEVC Main 10")
        #expect(byLabel["Range"] == "HDR10")
        #expect(byLabel["Audio"] == "ATMOS 7.1")
    }

    @Test("A source the server could not probe projects to nothing")
    func unprobedSourceProjectsToNil() {
        var empty = MediaSourceInfo()
        empty.id = "src1"
        #expect(MediaSourceProjection.streams(for: empty) == nil)
        #expect(MediaSourceProjection.infoFields(for: empty).isEmpty)
    }

    @Test("A picker row prefers the server's own title, and marks externals exactly once")
    func streamDisplay() {
        var titled = subtitleStream(index: 1, external: true)
        titled.displayTitle = "English (SRT)"
        #expect(MediaSourceProjection.display(for: titled) == "English (SRT) (external)")

        titled.displayTitle = "English - External"
        #expect(MediaSourceProjection.display(for: titled) == "English - External")

        var embedded = subtitleStream(index: 2, external: false)
        embedded.title = "Forced"
        #expect(MediaSourceProjection.display(for: embedded) == "Forced · PGSSUB · (eng)")

        var bare = MediaStream()
        bare.type = .subtitle
        bare.index = 3
        #expect(MediaSourceProjection.display(for: bare) == "Unknown")
    }

    @Test("The range label reports the source's own dynamic range")
    func hdrLabels() {
        #expect(MediaSourceProjection.hdrLabel(.hdr10) == "HDR10")
        #expect(MediaSourceProjection.hdrLabel(.hdr10Plus) == "HDR10+")
        #expect(MediaSourceProjection.hdrLabel(.hlg) == "HLG")
        #expect(MediaSourceProjection.hdrLabel(.dovi) == "Dolby Vision")
        #expect(MediaSourceProjection.hdrLabel(.doviWithHDR10) == "Dolby Vision")
        #expect(MediaSourceProjection.hdrLabel(.sdr) == "SDR")
        #expect(MediaSourceProjection.hdrLabel(.unknown) == "SDR")
        #expect(MediaSourceProjection.hdrLabel(nil) == "SDR")
    }

    @Test("The audio pill names spatial formats, friendly codecs, and gives up on nothing")
    func audioPillLabels() {
        var stream = audioStream(index: 1, language: "eng")
        #expect(MediaSourceProjection.audioPillLabel(stream) == "ATMOS 7.1")

        stream.profile = "DTS-X"
        #expect(MediaSourceProjection.audioPillLabel(stream) == "DTS:X 7.1")

        stream.profile = nil
        stream.codec = "eac3"
        stream.channelLayout = "5.1(side)"
        stream.channels = 6
        #expect(MediaSourceProjection.audioPillLabel(stream) == "DD+ 5.1")

        stream.codec = "vorbis"
        stream.channelLayout = "stereo"
        stream.channels = 2
        #expect(MediaSourceProjection.audioPillLabel(stream) == "VORBIS 2.0")

        stream.codec = nil
        #expect(MediaSourceProjection.audioPillLabel(stream) == nil)
    }

    @Test("The channel badge prefers the layout and falls back to the count")
    func channelBadges() {
        func badge(layout: String?, channels: Int?) -> String {
            var stream = MediaStream()
            stream.type = .audio
            stream.channelLayout = layout
            stream.channels = channels
            return MediaSourceProjection.channelBadge(stream)
        }
        #expect(badge(layout: "5.1(side)", channels: 6) == "5.1")
        #expect(badge(layout: "7.1", channels: 8) == "7.1")
        // A named layout is not a badge, so the count decides.
        #expect(badge(layout: "stereo", channels: 2) == "2.0")
        #expect(badge(layout: nil, channels: 8) == "7.1")
        #expect(badge(layout: nil, channels: 1) == "1.0")
        #expect(badge(layout: nil, channels: 3) == "3ch")
        #expect(badge(layout: nil, channels: 0).isEmpty)
        #expect(badge(layout: nil, channels: nil).isEmpty)
    }

    @Test("Byte sizes read the same as on Windows, whatever the locale")
    func byteFormatting() {
        #expect(InvariantFormat.bytes(0) == "0 B")
        #expect(InvariantFormat.bytes(512) == "512 B")
        #expect(InvariantFormat.bytes(1536) == "1.5 KB")
        #expect(InvariantFormat.bytes(5 * 1_048_576) == "5 MB")
        #expect(InvariantFormat.bytes(1_610_612_736) == "1.5 GB")
        #expect(InvariantFormat.bytes(-1).isEmpty)
    }
}
