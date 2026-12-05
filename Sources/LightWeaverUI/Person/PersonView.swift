import LightWeaverCore
import SwiftUI

/// The person page's sizes: a 280 pt left column and a six-line bio, narrowing to 200 pt and
/// four lines below 1,000 pt so the filmography keeps five columns at 960. Widths and gaps grow
/// by the content scale on wide windows.
enum PersonPageMetrics {
    static let narrowWidth: CGFloat = 1_000
    static let columnGap: CGFloat = 32
    static let gutter: CGFloat = 24
    static let gridRowSpacing: CGFloat = 18
    static let gridColumnSpacing: CGFloat = 14

    static func leftWidth(isNarrow: Bool) -> CGFloat { isNarrow ? 200 : 280 }
    static func bioLines(isNarrow: Bool) -> Int { isNarrow ? 4 : 6 }
    static func cardMinimum(isNarrow: Bool) -> CGFloat { isNarrow ? 120 : 128 }

    /// As many equal columns as fit at the minimum card width, at least one.
    static func columns(width: CGFloat, isNarrow: Bool, scale: CGFloat = 1) -> [GridItem] {
        let minimum = cardMinimum(isNarrow: isNarrow) * scale
        let spacing = gridColumnSpacing * scale
        let count = max(1, Int(((width + spacing) / (minimum + spacing)).rounded(.down)))
        return Array(
            repeating: GridItem(.flexible(), spacing: spacing, alignment: .top),
            count: count
        )
    }
}

/// A cast or crew member: photo, name, roles, dates and bio in a fixed left column, and the
/// filmography grouped by role scrolling beside it.
public struct PersonView: View {
    @Bindable var model: PersonModel
    let onOpenItem: (MediaItem) -> Void
    let onPlayItem: ((MediaItem) -> Void)?
    let cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)?

    @State private var width: CGFloat = 1_200
    @Environment(\.contentScale) private var scale

    public init(
        model: PersonModel,
        onOpenItem: @escaping (MediaItem) -> Void,
        onPlayItem: ((MediaItem) -> Void)? = nil,
        cardActionHandler: ((MediaItem, MediaCardOverflowCommand) -> Void)? = nil
    ) {
        self.model = model
        self.onOpenItem = onOpenItem
        self.onPlayItem = onPlayItem
        self.cardActionHandler = cardActionHandler
    }

    private var isNarrow: Bool { width < PersonPageMetrics.narrowWidth }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(NativeTheme.window)
            .tint(NativeTheme.controlTint)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .accessibilityElement(children: .contain)
            .lightWeaverIdentifier(.personRoot)
            .onAppear { model.start() }
    }

    @ViewBuilder
    private var content: some View {
        if model.details == nil && model.credits.isEmpty {
            if model.isLoading || model.errorMessage == nil {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                PersonLoadFailure(message: model.errorMessage ?? "", retry: { model.load() })
            }
        } else {
            HStack(alignment: .top, spacing: PersonPageMetrics.columnGap * scale) {
                ScrollView(.vertical) {
                    PersonProfileColumn(model: model, isNarrow: isNarrow)
                        .padding(.bottom, PersonPageMetrics.gutter * scale)
                }
                .scrollIndicators(.never)
                .frame(width: PersonPageMetrics.leftWidth(isNarrow: isNarrow) * scale)

                PersonFilmography(
                    model: model,
                    isNarrow: isNarrow,
                    onOpenItem: onOpenItem,
                    onPlayItem: onPlayItem,
                    cardActionHandler: cardActionHandler
                )
            }
            .padding(.top, 20 * scale)
            .padding(.leading, PersonPageMetrics.gutter * scale)
        }
    }
}

/// The fixed column: photo, name, roles, dates and the bio that More expands in place.
struct PersonProfileColumn: View {
    @Bindable var model: PersonModel
    let isNarrow: Bool

    @State private var fullBioHeight: CGFloat = 0
    @State private var shownBioHeight: CGFloat = 0
    @Environment(\.contentScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 12 * scale) {
            PersonPhotoFrame {
                NativeCardArtwork(url: model.details?.imageURL, style: .person)
            }
            .accessibilityHidden(true)
            .lightWeaverIdentifier(.personPhoto)

            VStack(alignment: .leading, spacing: 4 * scale) {
                Text(model.name)
                    .scaledFont(size: 26, weight: .bold)
                    .tracking(-0.26)
                    .foregroundStyle(NativeTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .lightWeaverIdentifier(.personName)
                if !model.rolesLine.isEmpty {
                    Text(model.rolesLine)
                        .scaledFont(size: 13)
                        .foregroundStyle(NativeTheme.text2)
                }
                if !model.lifeLine.isEmpty {
                    Text(model.lifeLine)
                        .scaledFont(size: 12.5)
                        .foregroundStyle(NativeTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 4 * scale)

            if let bio = model.details?.overview {
                bioText(bio)
            }
        }
    }

    private var bioLineLimit: Int? {
        model.isBioExpanded ? nil : PersonPageMetrics.bioLines(isNarrow: isNarrow)
    }

    private func bioText(_ bio: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(bio)
                .scaledFont(size: 13)
                .lineSpacing(4)
                .foregroundStyle(NativeTheme.text2)
                .lineLimit(bioLineLimit)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    shownBioHeight = $0
                }
                .background(alignment: .topLeading) {
                    Text(bio)
                        .scaledFont(size: 13)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            fullBioHeight = $0
                        }
                }
                .textSelection(.enabled)
                .lightWeaverIdentifier(.personBio)

            if model.isBioExpanded || fullBioHeight > shownBioHeight + 1 {
                Button(model.isBioExpanded ? "Less" : "More") {
                    model.isBioExpanded.toggle()
                }
                .buttonStyle(.plain)
                .scaledFont(size: 12.5)
                .foregroundStyle(NativeTheme.text)
                .lightWeaverIdentifier(.personBioMore)
            }
        }
    }
}

/// The photo's 3:4 frame. The frame sets the size and the artwork fills it, so a portrait
/// of any shape keeps the column's layout.
struct PersonPhotoFrame<Artwork: View>: View {
    @ViewBuilder let artwork: Artwork

    var body: some View {
        NativeTheme.placeholder
            .aspectRatio(3 / 4, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { artwork }
            .clipShape(RoundedRectangle(cornerRadius: NativeTheme.cardRadius))
    }
}

/// A page that couldn't load for a reason other than the server being away.
private struct PersonLoadFailure: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            NativeUnavailableState(
                systemImage: "person.crop.circle.badge.exclamationmark",
                title: "Couldn’t load this person",
                message: message
            )
            .fixedSize(horizontal: false, vertical: true)
            Button("Try Again", action: retry)
                .glassButtonStyle()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
