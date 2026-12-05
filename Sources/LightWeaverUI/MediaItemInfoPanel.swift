import AppKit
import LightWeaverCore
import SwiftUI

/// The details panel beside the player: title, badges, the item's actions, the media
/// version, its overview and technical summary; playback starts from the player itself.
/// Scrolls inside its own frame so it never pushes the player out of the window.
public struct MediaItemInfoPanel: View {
    private let item: MediaItem
    private let mediaInfo: [MediaInfoField]
    private let isWatched: Bool
    private let isFavorite: Bool
    private let sources: [MediaSourceChoice]
    private let selectedSourceID: String?
    private let canChangeSource: Bool
    private let onSelectSource: (MediaSourceChoice) -> Void
    private let onToggleWatched: () -> Void
    private let onToggleFavorite: () -> Void
    private let onDownload: (() -> Void)?

    public init(
        item: MediaItem,
        mediaInfo: [MediaInfoField] = [],
        isWatched: Bool,
        isFavorite: Bool,
        sources: [MediaSourceChoice] = [],
        selectedSourceID: String? = nil,
        canChangeSource: Bool = true,
        onSelectSource: @escaping (MediaSourceChoice) -> Void = { _ in },
        onToggleWatched: @escaping () -> Void,
        onToggleFavorite: @escaping () -> Void,
        onDownload: (() -> Void)? = nil
    ) {
        self.item = item
        self.mediaInfo = mediaInfo
        self.isWatched = isWatched
        self.isFavorite = isFavorite
        self.sources = sources
        self.selectedSourceID = selectedSourceID
        self.canChangeSource = canChangeSource
        self.onSelectSource = onSelectSource
        self.onToggleWatched = onToggleWatched
        self.onToggleFavorite = onToggleFavorite
        self.onDownload = onDownload
    }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                headerTitles
                metadataBadges
                MediaItemActionRow(
                    item: item,
                    isWatched: isWatched,
                    isFavorite: isFavorite,
                    onToggleWatched: onToggleWatched,
                    onToggleFavorite: onToggleFavorite,
                    onDownload: onDownload
                )
                versionPicker
                if let overview = item.overview, !overview.isEmpty {
                    Text(overview)
                        .nativeFont(.body)
                        .lineSpacing(3)
                        .foregroundStyle(NativeTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                technicalMediaInfo
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(NativeTheme.box, in: RoundedRectangle(cornerRadius: NativeTheme.boxRadius))
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.boxRadius)
                .strokeBorder(NativeTheme.boxBorder, lineWidth: 0.5)
        }
        .tint(NativeTheme.controlTint)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.mediaItemInfoPanel)
    }

    private var headerTitles: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.name)
                .nativeFont(.pageTitle)
                .foregroundStyle(NativeTheme.text)
                .fixedSize(horizontal: false, vertical: true)

            if item.type == .episode, !item.cardSubtitle.isEmpty {
                Text(item.cardSubtitle)
                    .nativeFont(.body)
                    .foregroundStyle(NativeTheme.text2)
            }
        }
    }

    private var metadataBadges: some View {
        HStack(spacing: 6) {
            ForEach(Array(metadataFacts.enumerated()), id: \.offset) { index, fact in
                if index > 0 {
                    Text("·").foregroundStyle(NativeTheme.text3)
                }
                Group {
                    if let symbol = fact.symbol {
                        Label(fact.text, systemImage: symbol)
                            .labelStyle(.titleAndIcon)
                    } else {
                        Text(fact.text)
                    }
                }
                .accessibilityIdentifier(fact.identifier)
            }
        }
        .nativeFont(.body)
        .foregroundStyle(NativeTheme.text2)
        .lineLimit(1)
    }

    private var metadataFacts: [MetadataFact] {
        var facts: [MetadataFact] = []
        if let year = item.productionYear {
            facts.append(MetadataFact(text: String(year), identifier: "mediaItem.badge.year"))
        }
        if !item.runtimeDisplay.isEmpty {
            facts.append(MetadataFact(
                text: item.runtimeDisplay, identifier: "mediaItem.badge.runtime"
            ))
        }
        if let rating = item.officialRating, !rating.isEmpty {
            facts.append(MetadataFact(text: rating, identifier: "mediaItem.badge.officialRating"))
        }
        if let community = item.communityRating {
            facts.append(MetadataFact(
                text: String(format: "%.1f", community),
                symbol: "star.fill",
                identifier: "mediaItem.badge.communityRating"
            ))
        }
        return facts
    }

    @ViewBuilder
    private var versionPicker: some View {
        if sources.count > 1 {
            HStack(spacing: 12) {
                Text("Version")
                    .nativeFont(.label)
                    .foregroundStyle(NativeTheme.text2)
                    .frame(width: 88, alignment: .leading)
                Menu {
                    ForEach(sources) { source in
                        Button(source.label) { onSelectSource(source) }
                    }
                } label: {
                    Label(
                        sources.first { $0.id == selectedSourceID }?.label ?? sources[0].label,
                        systemImage: "film.stack"
                    )
                    .lineLimit(1)
                    .truncationMode(.middle)
                }
                .glassMenuStyle(truncates: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(!canChangeSource)
                .help(canChangeSource ? "Media version" : "Stop playback to change the version")
                .accessibilityLabel("Media version")
                .accessibilityIdentifier("mediaItem.versionPicker")
            }
        }
    }

    @ViewBuilder
    private var technicalMediaInfo: some View {
        if !mediaInfo.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Media")
                    .nativeFont(.sectionHeading)
                    .foregroundStyle(NativeTheme.text)

                ForEach(Array(mediaInfo.enumerated()), id: \.offset) { _, field in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(field.label)
                            .nativeFont(.label)
                            .foregroundStyle(NativeTheme.text3)
                            .frame(width: 88, alignment: .leading)
                        Text(field.value)
                            .scaledFont(size: 12, design: .monospaced)
                            .foregroundStyle(NativeTheme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

/// One fact in the line under the title: year, runtime, rating or community score.
private struct MetadataFact {
    let text: String
    var symbol: String?
    let identifier: String
}

/// Mark Watched, Favorite, Download and Trailer for one item. Drops the labels before it
/// would wrap or clip.
struct MediaItemActionRow: View {
    let item: MediaItem
    let isWatched: Bool
    let isFavorite: Bool
    let onToggleWatched: () -> Void
    let onToggleFavorite: () -> Void
    let onDownload: (() -> Void)?

    private var canDownload: Bool {
        onDownload != nil && (item.type == .movie || item.type == .episode)
    }

    private var trailerURL: URL? {
        item.trailerURL.flatMap { $0.isEmpty ? nil : URL(string: $0) }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }
                .fixedSize(horizontal: true, vertical: false)
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) { buttons }
        }
    }

    @ViewBuilder private var buttons: some View {
        ActionButton(
            title: isWatched ? "Watched" : "Mark Watched",
            symbol: isWatched ? "checkmark.circle.fill" : "checkmark.circle",
            isActive: isWatched,
            id: .mediaItemWatchedButton,
            perform: onToggleWatched
        )
        ActionButton(
            title: "Favorite",
            symbol: isFavorite ? "star.fill" : "star",
            isActive: isFavorite,
            id: .mediaItemFavoriteButton,
            perform: onToggleFavorite
        )
        .accessibilityValue(isFavorite ? "Favorite" : "Not favorite")
        if canDownload, let onDownload {
            ActionButton(
                title: "Download",
                symbol: "arrow.down.circle",
                id: AccessibilityIdentifier(rawValue: "mediaItem.downloadButton"),
                perform: onDownload
            )
        }
        if let trailerURL {
            ActionButton(
                title: "Trailer",
                symbol: "film",
                id: .mediaItemTrailerButton
            ) {
                NSWorkspace.shared.open(trailerURL)
            }
        }
    }
}

/// A glass text button with its icon; brighter while its state is on.
private struct ActionButton: View {
    let title: String
    let symbol: String
    var isActive = false
    let id: AccessibilityIdentifier
    let perform: () -> Void

    var body: some View {
        Button(action: perform) {
            Label(title, systemImage: symbol)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .glassButtonStyle(prominent: isActive)
        .help(title)
        .accessibilityLabel(title)
        .lightWeaverIdentifier(id)
    }
}
