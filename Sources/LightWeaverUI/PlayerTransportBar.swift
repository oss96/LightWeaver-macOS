import LightWeaverCore
import LightWeaverPlayer
import SwiftUI

/// The bottom OSD: the seek row free on the picture — current time, the chaptered track,
/// remaining or total time — over floating clear glass groups of controls. Its flyouts are
/// drawn by ``PlayerOverlayRoot`` inside the window, never as separate popover windows.
struct PlayerTransportBar: View {
    let model: PlayerOsdModel
    /// The bar is wide enough for an inline volume slider (1200 pt and up).
    var isWide = true

    @State private var showsRemaining = true

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text(PlaybackClock.timestamp(model.displayedPosition))
                    .foregroundStyle(NativeTheme.osdText.opacity(0.9))
                    .frame(width: 52, alignment: .leading)
                    .accessibilityLabel("Position")
                    .accessibilityValue(timeText)
                    .lightWeaverIdentifier(.playerTimeLabel)
                ScrubBar(model: model)
                Button { showsRemaining.toggle() } label: {
                    Text(trailingTime)
                        .foregroundStyle(NativeTheme.osdText2)
                        .frame(width: 64, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(showsRemaining ? "Show total time" : "Show remaining time")
                .lightWeaverIdentifier(.playerDurationToggle)
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .osdGlyphShadow()
            .padding(.horizontal, 6)

            ViewThatFits(in: .horizontal) {
                controlsRow(.full)
                controlsRow(.reduced)
                controlsRow(.minimal)
            }
        }
        .frame(height: NativeTheme.osdBarHeight, alignment: .bottom)
        .contentShape(Rectangle())
        .onHover { model.setPointerOverBar($0) }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.playerTransportBar)
    }

    private func controlsRow(_ density: OsdBarDensity) -> some View {
        HStack(spacing: NativeTheme.osdGroupGap) {
            playbackControls(density).osdGroup()
            OsdAudioGroup(model: model, density: density, isWide: isWide)
            Spacer(minLength: 12)
            playbackOptions(density).osdGroup()
        }
    }

    var timeText: String {
        "\(PlaybackClock.timestamp(model.displayedPosition))"
            + " / \(PlaybackClock.timestamp(model.duration))"
    }

    private var trailingTime: String {
        guard showsRemaining else { return PlaybackClock.timestamp(model.duration) }
        let remaining = max(0, model.duration - model.displayedPosition)
        return "−" + PlaybackClock.timestamp(remaining)
    }

    /// The numbered skip symbols only exist for the values SF Symbols ships.
    static func skipSymbol(_ base: String, _ seconds: Int) -> String {
        let numbered: Set<Int> = [5, 10, 15, 30, 45, 60, 75, 90]
        return numbered.contains(seconds) ? "\(base).\(seconds)" : base
    }

    func toggle(_ flyout: PlayerOsdFlyout) {
        model.openFlyout = model.openFlyout == flyout ? nil : flyout
    }
}

/// The seek bar: chapters as 2 pt gaps in a 4 pt track, the buffered span lighter than the
/// track, the played span in white, a 14 pt knob, and a trickplay preview with the
/// chapter name above the pointer. Click or drag to seek.
private struct ScrubBar: View {
    let model: PlayerOsdModel
    @State private var hoverFraction: Double?

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                SeekTrack(
                    chapters: model.chapterFractions,
                    played: model.progressFraction,
                    buffered: model.bufferedFraction
                )
                .frame(height: NativeTheme.osdSeekHeight)
                .allowsHitTesting(false)

                if let hoverFraction, !model.isScrubbing {
                    Rectangle()
                        .fill(NativeTheme.osdText.opacity(0.8))
                        .frame(width: 2, height: 16)
                        .offset(x: width * hoverFraction - 1)
                        .allowsHitTesting(false)
                }

                Circle()
                    .fill(NativeTheme.osdKnob)
                    .shadow(color: .black.opacity(0.5), radius: 1.5, y: 1)
                    .frame(width: NativeTheme.osdKnobDiameter, height: NativeTheme.osdKnobDiameter)
                    .offset(x: knobX(width: width))
                    .allowsHitTesting(false)

                DrawnSlider(
                    value: model.progressFraction,
                    range: 0...1,
                    trackHeight: 16,
                    thumbDiameter: 0,
                    label: "Seek",
                    valueDescription: "\(PlaybackClock.timestamp(model.displayedPosition))"
                        + " of \(PlaybackClock.timestamp(model.duration))",
                    actions: model.scrubSliderActions,
                    trackFill: AnyShapeStyle(Color.clear),
                    valueFill: AnyShapeStyle(Color.clear)
                )
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let point) where width > 0:
                    hoverFraction = min(1, max(0, point.x / width))
                default:
                    hoverFraction = nil
                }
            }
            .overlay(alignment: .bottomLeading) {
                previewBubble(width: width)
            }
        }
        .frame(height: 16)
        .onChange(of: model.isScrubbing) { _, isScrubbing in
            if !isScrubbing, hoverFraction != nil { hoverFraction = model.progressFraction }
        }
        .lightWeaverIdentifier(.playerScrubBar)
    }

    private func knobX(width: CGFloat) -> CGFloat {
        let radius = NativeTheme.osdKnobDiameter / 2
        let center = min(max(radius, width * model.progressFraction), width - radius)
        return center - radius
    }

    /// Mid-scrub the bubble follows the drag; otherwise it follows the hover, when there is
    /// one. Never hit-testable — a bubble that swallows the drag it annotates is a lid.
    @ViewBuilder
    private func previewBubble(width: CGFloat) -> some View {
        let fraction = model.isScrubbing ? model.progressFraction : hoverFraction
        if let fraction, model.duration > 0, width > 0 {
            let time = fraction * model.duration
            let halfWidth = ScrubPreviewBubble.width / 2
            ScrubPreviewBubble(
                time: time,
                chapter: model.chapterTitle(atSeconds: time),
                trickplay: model.trickplay,
                sheetImage: model.trickplaySheetImage
            )
            .fixedSize()
            .frame(width: ScrubPreviewBubble.width, alignment: .bottom)
            .offset(
                x: min(max(halfWidth, width * fraction), width - halfWidth) - halfWidth,
                y: -30
            )
            .allowsHitTesting(false)
        }
    }
}

/// The chaptered seek track, drawn with shapes.
private struct SeekTrack: View {
    let chapters: [Double]
    let played: Double
    let buffered: Double

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let bounds = [0] + chapters + [1]
            ZStack(alignment: .leading) {
                ForEach(0..<(bounds.count - 1), id: \.self) { index in
                    let start = bounds[index]
                    let end = bounds[index + 1]
                    let gap: CGFloat = index < bounds.count - 2 ? 2 : 0
                    let segmentWidth = max(0, width * (end - start) - gap)
                    ZStack(alignment: .leading) {
                        Rectangle().fill(NativeTheme.osdSeekTrack)
                        Rectangle()
                            .fill(NativeTheme.osdSeekBuffered)
                            .frame(width: segmentWidth * Self.share(of: buffered, start, end))
                        Rectangle()
                            .fill(NativeTheme.osdText)
                            .frame(width: segmentWidth * Self.share(of: played, start, end))
                    }
                    .frame(width: segmentWidth)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .offset(x: width * start)
                }
            }
        }
    }

    /// How much of the segment `start…end` lies before `fraction`, from 0 to 1.
    static func share(of fraction: Double, _ start: Double, _ end: Double) -> Double {
        guard end > start else { return 0 }
        return min(1, max(0, (fraction - start) / (end - start)))
    }
}

/// The trickplay frame above the pointer with its time and chapter. Without trickplay it is
/// only the time pill.
private struct ScrubPreviewBubble: View {
    static let width: CGFloat = 208

    let time: Double
    let chapter: String?
    let trickplay: TrickplayInfo?
    let sheetImage: (@MainActor (Int) async -> CGImage?)?

    @State private var tileImage: CGImage?

    var body: some View {
        VStack(spacing: 6) {
            if let tileImage {
                Image(tileImage, scale: 1, label: Text("Preview"))
                    .resizable()
                    .scaledToFill()
                    .frame(width: Self.width, height: 117)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.6), radius: 10, y: 6)
            }
            HStack(spacing: 6) {
                Text(PlaybackClock.timestamp(time))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(NativeTheme.osdText)
                if let chapter {
                    Text(chapter)
                        .foregroundStyle(NativeTheme.osdText2)
                        .lineLimit(1)
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color(rgb: 0x0A0A0C, opacity: 0.7), in: RoundedRectangle(cornerRadius: 6))
        }
        .task(id: time) {
            await loadThumbnail()
        }
    }

    private func loadThumbnail() async {
        guard let trickplay, let sheetImage else { return }
        guard let tile = trickplay.tile(atSeconds: time) else { return }
        guard let sheet = await sheetImage(tile.sheetIndex) else { return }
        tileImage = sheet.cropping(to: tile.pixelRect)
    }
}

/// The inline volume slider: click anywhere along the track to set the level, drag to
/// adjust, drawn with shapes so the live picture survives.
struct VolumeSlider: View {
    let value: Double
    let actions: SliderActions
    var width: CGFloat = NativeTheme.osdVolumeSliderWidth

    var body: some View {
        DrawnSlider(
            value: value,
            range: 0...100,
            step: 1,
            adjustStep: 5,
            thumbDiameter: 0,
            label: "Volume",
            valueDescription: "\(Int(value.rounded())) percent",
            actions: actions,
            trackFill: AnyShapeStyle(NativeTheme.osdSeekTrack),
            valueFill: AnyShapeStyle(NativeTheme.osdVolumeFill)
        )
        .frame(width: width)
    }
}
