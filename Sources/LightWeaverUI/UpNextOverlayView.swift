import LightWeaverCore
import SwiftUI

/// The Up Next card: the next item with a countdown ring, Play now and Cancel.
///
/// Composited directly above the mpv surface, so it is drawn with shapes and text only and
/// never introduces an AppKit-backed control.
public struct UpNextOverlayView: View {
    let model: PlayerQueueModel

    public init(model: PlayerQueueModel) {
        self.model = model
    }

    private var nextItem: MediaItem? {
        switch model.upNextState {
        case .countingDown(_, let item), .manualOffer(let item):
            item
        default:
            nil
        }
    }

    private var countdownSeconds: Int? {
        if case .countingDown(let secs, _) = model.upNextState {
            return secs
        }
        return nil
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnail
                .frame(width: 136, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 3) {
                Group {
                    if let seconds = countdownSeconds {
                        Text("Up next in \(seconds) s")
                    } else {
                        Text("Up next")
                    }
                }
                .font(.system(size: 11.5))
                .foregroundStyle(NativeTheme.osdText2)
                .lightWeaverIdentifier(.playerUpNextCountdown)

                if let item = nextItem {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(NativeTheme.osdText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .lightWeaverIdentifier(.playerUpNextTitle)
                    if let detail = detailText(for: item) {
                        Text(detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(NativeTheme.osdText3)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    Button(action: model.playNowUpNext) {
                        Label("Play now", systemImage: "play.fill")
                    }
                    .buttonStyle(UpNextButtonStyle(isPrimary: true))
                    .lightWeaverIdentifier(.playerUpNextPlayNow)

                    Button("Cancel", action: model.dismissUpNext)
                        .buttonStyle(UpNextButtonStyle(isPrimary: false))
                        .lightWeaverIdentifier(.playerUpNextDismiss)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(width: 380)
        .osdGlass(
            in: RoundedRectangle(cornerRadius: NativeTheme.osdFlyoutRadius),
            shade: NativeTheme.osdFlyoutShade
        )
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.playerUpNextOverlay)
    }

    private var thumbnail: some View {
        ZStack {
            Color(rgb: 0x1C1C1E)
            if let seconds = countdownSeconds {
                CountdownRing(
                    seconds: seconds,
                    progress: Double(seconds) / Double(max(1, model.autoPlayCountdownSeconds))
                )
                .frame(width: 36, height: 36)
            } else {
                Image(systemName: "play.rectangle.fill")
                    .font(.title3)
                    .foregroundStyle(NativeTheme.osdText3)
            }
        }
    }

    private func detailText(for item: MediaItem) -> String? {
        if item.type == .episode {
            var parts: [String] = []
            if let series = item.seriesName {
                parts.append(series)
            }
            if let season = item.parentIndexNumber, let episode = item.indexNumber {
                parts.append("S\(season) · E\(episode)")
            } else if let episode = item.indexNumber {
                parts.append("E\(episode)")
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        return item.productionYear.map { "\($0)" }
    }
}

private struct UpNextButtonStyle: ButtonStyle {
    let isPrimary: Bool

    func makeBody(configuration: Configuration) -> some View {
        UpNextButtonBody(configuration: configuration, isPrimary: isPrimary)
    }
}

private struct UpNextButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isPrimary: Bool
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 12.5, weight: isPrimary ? .semibold : .regular))
            .foregroundStyle(isPrimary ? NativeTheme.osdText : NativeTheme.osdText.opacity(0.85))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(fill))
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }

    private var fill: Color {
        if isPrimary {
            return Color.white.opacity(isHovered || configuration.isPressed ? 0.2 : 0.14)
        }
        return isHovered || configuration.isPressed ? NativeTheme.osdRowHover : .clear
    }
}

/// The countdown ring around the seconds left, drawn with shapes rather than a progress view.
private struct CountdownRing: View {
    let seconds: Int
    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.15), lineWidth: 3)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(NativeTheme.osdText, style: StrokeStyle(lineWidth: 3))
                .rotationEffect(.degrees(-90))
            Text("\(seconds)")
                .font(.system(size: 13, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(NativeTheme.osdText)
        }
        .background(Circle().fill(Color(rgb: 0x0E0E10, opacity: 0.9)).padding(3))
    }
}
