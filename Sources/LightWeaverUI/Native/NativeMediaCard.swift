import LightWeaverCore
import SwiftUI

/// What the card draws over its artwork for a given hover state: the count badge and the
/// watched check give way to the action pill while the pointer is over the card.
struct NativeCardOverlay: Equatable {
    let showsBadge: Bool
    let showsWatchedMark: Bool
    let showsActions: Bool
    let actionsBottomInset: CGFloat

    init(model: MediaCardModel, isHovered: Bool, showsWatchedBadge: Bool = true) {
        showsBadge = model.badge != nil && !isHovered
        showsWatchedMark = model.isWatched && showsWatchedBadge && !isHovered
            && model.badge == nil
        showsActions = isHovered
        actionsBottomInset = model.progress == nil ? 6 : 18
    }
}

/// The native card in the design's four shapes: artwork with a count badge, watched check and
/// progress, a title and caption below, and on hover or keyboard focus a glass play button in
/// the middle and a pill with toggle watched and the item menu.
struct NativeMediaCard<Artwork: View>: View {
    let model: MediaCardModel
    let style: MediaCardArtworkStyle
    let actions: MediaCardActions
    let identifiers: MediaCardAccessibilityIdentifiers
    var showsTitle = true
    var showsWatchedBadge = true
    @ViewBuilder let artworkContent: () -> Artwork

    @State private var isHovered = false
    @FocusState private var focusedControl: NativeCardControl?
    @Environment(\.isFocusEffectEnabled) private var showsFocusRing
    @Environment(\.contentScale) private var scale

    private var overlay: NativeCardOverlay {
        NativeCardOverlay(
            model: model,
            isHovered: isHovered || (focusedControl != nil && showsFocusRing),
            showsWatchedBadge: showsWatchedBadge
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7 * scale) {
            Button(action: open) {
                artwork
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .focused($focusedControl, equals: .open)
            .accessibilityLabel(model.title)
            .accessibilityHint("Open details")
            .lightWeaverIdentifier(identifiers.open)
            .overlay {
                if focusedControl == .open, showsFocusRing {
                    RoundedRectangle(cornerRadius: NativeTheme.cardRadius)
                        .strokeBorder(NativeTheme.focusRing, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if overlay.showsActions, canPlay { playButton }
            }
            .overlay(alignment: .bottomTrailing) {
                if overlay.showsActions, hasPillActions {
                    actionPill
                        .padding(.trailing, 6)
                        .padding(.bottom, overlay.actionsBottomInset)
                }
            }

            if showsTitle {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 2 * scale) {
                        Text(model.title)
                            .font(.system(size: 13 * scale, weight: .medium))
                            .foregroundStyle(NativeTheme.text)
                        NativeCardCaption(model: model)
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityRemoveTraits(.isButton)
            }
        }
        .trackingHover($isHovered)
        .contextMenu {
            if !commands.isEmpty || canPlay { commandItems }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(identifiers.root)
    }

    private func open() {
        DiagnosticLogStore.shared.record(.component, .mediaCard, .open)
        actions.open()
    }

    private var artwork: some View {
        NativeTheme.placeholder
            .aspectRatio(style.aspectRatio, contentMode: .fit)
            .overlay { artworkContent() }
            .overlay {
                if isHovered { Color.white.opacity(0.05) }
            }
            .overlay(alignment: .topTrailing) { cornerMark }
            .overlay(alignment: .bottom) {
                if let progress = model.progress {
                    NativeProgressTrack(progress: progress)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 7)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: NativeTheme.cardRadius))
            .contentShape(RoundedRectangle(cornerRadius: NativeTheme.cardRadius))
    }

    @ViewBuilder
    private var cornerMark: some View {
        if overlay.showsBadge, let badge = model.badge {
            Text(badge)
                .font(.system(size: 11 * scale, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6 * scale)
                .frame(minWidth: 20 * scale, minHeight: 20 * scale)
                .background(NativeTheme.accent, in: Capsule())
                .padding(6 * scale)
                .lightWeaverIdentifier(identifiers.badge)
        } else if overlay.showsWatchedMark {
            Image(systemName: "checkmark")
                .font(.system(size: 10 * scale, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20 * scale, height: 20 * scale)
                .background(NativeTheme.badgeFill, in: Circle())
                .padding(6 * scale)
                .lightWeaverIdentifier(identifiers.watched)
        }
    }

    private var canPlay: Bool {
        model.isPlayable && actions.play != nil
    }

    private var canToggleWatched: Bool {
        model.supportsUserState && actions.setWatched != nil
    }

    private var hasPillActions: Bool {
        canToggleWatched || !commands.isEmpty
    }

    /// The design's dark frosted pill, so the white glyphs read on bright artwork too.
    private var actionPill: some View {
        actionButtons
            .padding(2)
            .darkFrostedGlass(in: Capsule())
    }

    /// Play, centred on the artwork as a round button of lightly frosted clear glass.
    private var playButton: some View {
        Button {
            DiagnosticLogStore.shared.record(.component, .mediaCard, .start)
            actions.play?()
        } label: {
            Image(systemName: "play.fill")
                .font(.system(size: 17))
                .accessibilityLabel("Play \(model.title)")
        }
        .buttonStyle(CardPlayButtonStyle())
        .focused($focusedControl, equals: .play)
        .help("Play")
        .lightWeaverIdentifier(identifiers.play)
    }

    private var actionButtons: some View {
        HStack(spacing: 2) {
            if canToggleWatched, let setWatched = actions.setWatched {
                Button {
                    DiagnosticLogStore.shared.record(.component, .mediaCard, .watched)
                    setWatched(!model.isWatched)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: model.isWatched ? .bold : .medium))
                        .accessibilityLabel(model.isWatched ? "Mark unplayed" : "Mark played")
                }
                .cardPillButton(isOn: model.isWatched)
                .focused($focusedControl, equals: .watched)
                .help(model.isWatched ? "Mark unplayed" : "Mark played")
                .lightWeaverIdentifier(identifiers.watchedToggle)
            }
            if !commands.isEmpty {
                Menu {
                    commandItems
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .medium))
                        .accessibilityLabel("More actions for \(model.title)")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: NativeTheme.glassCircleSize, height: NativeTheme.glassCircleSize)
                .modifier(CardPillHover())
                .tint(.white)
                .foregroundStyle(.white)
                .focused($focusedControl, equals: .overflow)
                .help("More")
                .lightWeaverIdentifier(identifiers.overflow)
            }
        }
    }

    private var commands: [MediaCardOverflowCommand] {
        actions.orderedCommands(for: model)
    }

    @ViewBuilder
    private var commandItems: some View {
        if canPlay, let play = actions.play {
            Button("Play", systemImage: "play.fill", action: play)
            if !commands.isEmpty { Divider() }
        }
        ForEach(commands) { command in
            Button(command.title, systemImage: command.systemImage) {
                DiagnosticLogStore.shared.record(.component, .mediaCard, command.diagnosticAction)
                actions.handler(for: command)?()
            }
            .lightWeaverIdentifier(identifiers.command(command))
        }
    }
}

extension NativeMediaCard where Artwork == NativeCardArtwork {
    init(
        model: MediaCardModel,
        style: MediaCardArtworkStyle,
        actions: MediaCardActions,
        identifiers: MediaCardAccessibilityIdentifiers,
        showsTitle: Bool = true,
        showsWatchedBadge: Bool = true
    ) {
        self.init(
            model: model,
            style: style,
            actions: actions,
            identifiers: identifiers,
            showsTitle: showsTitle,
            showsWatchedBadge: showsWatchedBadge
        ) {
            NativeCardArtwork(url: model.artworkURL, style: style)
        }
    }
}

/// The item's artwork filling the card, or the placeholder glyph while it loads or is missing.
struct NativeCardArtwork: View {
    let url: URL?
    let style: MediaCardArtworkStyle

    var body: some View {
        FittedArtwork(url: url) { phase in
            if case let .success(image) = phase {
                image.resizable().scaledToFill()
            } else {
                Image(systemName: style.placeholderSystemImage)
                    .scaledFont(size: 26, weight: .light)
                    .foregroundStyle(NativeTheme.text3)
            }
        }
    }
}

/// The caption under a card's title. Its sub-line truncates first, so the time left (or a
/// filmography's year) always stays readable.
struct NativeCardCaption: View {
    let model: MediaCardModel

    var body: some View {
        HStack(spacing: 0) {
            Text(model.caption.isEmpty ? " " : model.subtitle)
            if !model.remainingText.isEmpty {
                Text(model.subtitle.isEmpty ? model.remainingText : " · \(model.remainingText)")
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .scaledFont(size: 11.5)
        .foregroundStyle(NativeTheme.text2)
        .lineLimit(1)
    }
}

private enum NativeCardControl: Hashable {
    case open
    case play
    case watched
    case overflow
}

private struct NativeProgressTrack: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(NativeTheme.accentForeground)
                .frame(width: proxy.size.width * progress)
        }
        .frame(height: 4)
        .background(Color.white.opacity(0.22), in: Capsule())
        .clipShape(Capsule())
    }
}

extension View {
    /// A round button inside the card's dark pill, filled white with a dark glyph while `isOn`.
    fileprivate func cardPillButton(isOn: Bool = false) -> some View {
        buttonStyle(CardPillButtonStyle(isOn: isOn))
    }
}

/// A 28 pt round button in the card's pill: white glyph, a light fill under the pointer and a
/// dip when pressed; while on, a white disc with a dark glyph.
private struct CardPillButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isOn ? Color.black.opacity(0.85) : .white)
            .frame(width: NativeTheme.glassCircleSize, height: NativeTheme.glassCircleSize)
            .background(isOn ? Color.white.opacity(0.92) : .clear, in: Circle())
            .animation(NativeTheme.hoverAnimation, value: isOn)
            .contentShape(Circle())
            .contentShape(.focusEffect, Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(NativeTheme.hoverAnimation, value: configuration.isPressed)
            .modifier(CardPillHover())
    }
}

/// The light fill under the pointer of a control in the card's pill.
private struct CardPillHover: ViewModifier {
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(isHovered ? NativeTheme.press : .clear, in: Circle())
            .animation(NativeTheme.hoverAnimation, value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// The card's 44 pt round play button: clear Liquid Glass with a light frost, a lit rim and a
/// white glyph with a soft shadow; it swells a little under the pointer and dips when pressed.
private struct CardPlayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CardPlayButtonBody(configuration: configuration)
    }
}

private struct CardPlayButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            .offset(x: 2)
            .frame(width: NativeTheme.cardPlaySize, height: NativeTheme.cardPlaySize)
            .background {
                Circle()
                    .fill(.ultraThinMaterial)
                    .opacity(NativeTheme.cardPlayFrost)
                    .overlay { Circle().fill(NativeTheme.cardPlayTint) }
                    .glassEffect(.clear, in: Circle())
                    .overlay {
                        Circle().strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.55), Color.white.opacity(0.1)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                    }
            }
            .contentShape(Circle())
            .contentShape(.focusEffect, Circle())
            .scaleEffect(configuration.isPressed ? 0.95 : isHovered ? 1.05 : 1)
            .animation(NativeTheme.lensAnimation, value: configuration.isPressed)
            .animation(NativeTheme.lensAnimation, value: isHovered)
            .onHover { isHovered = $0 }
    }
}
