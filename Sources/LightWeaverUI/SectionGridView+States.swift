import SwiftUI

/// "Home ›" above the title; returns to the page the section was opened from.
struct SectionBreadcrumb: View {
    let title: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Text(title)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 12))
            .foregroundStyle(isHovered ? NativeTheme.text : NativeTheme.text2)
            .padding(.vertical, 2)
            .padding(.horizontal, 4)
            .background(
                isHovered ? NativeTheme.hover : .clear, in: RoundedRectangle(cornerRadius: 4)
            )
            .contentShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .padding(.leading, -4)
        .onHover { isHovered = $0 }
        .lightWeaverIdentifier(.sectionBreadcrumb)
    }
}

/// A section with nothing in it.
struct SectionEmptyState: View {
    let title: String

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("Nothing in \(title)")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
            } icon: {
                Image(systemName: "film.stack")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(NativeTheme.text3)
            }
        }
        .padding(.bottom, 80)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.sectionEmptyState)
    }
}

/// The first page failed, so there is nothing to show but the reason and a retry.
struct SectionErrorState: View {
    let title: String
    let message: String
    let onRetry: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("\(title) could not be loaded")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(NativeTheme.text3)
            }
        } description: {
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
        } actions: {
            if let onRetry {
                Button("Try again", action: onRetry)
                    .glassButtonStyle(prominent: true)
                    .lightWeaverIdentifier(.sectionRetry)
            }
        }
        .padding(.bottom, 80)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.sectionErrorState)
    }
}

/// A later page failed under items already shown.
struct SectionPageErrorRow: View {
    let message: String
    let onRetry: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
            if let onRetry {
                Button("Try again", action: onRetry)
                    .lightWeaverIdentifier(.sectionRetry)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.sectionErrorState)
    }
}

/// Placeholder cards in the section's own shape, shown only after a 150 ms wait.
struct SectionSkeletonGrid: View {
    let style: MediaCardArtworkStyle
    let columns: [GridItem]
    @Environment(\.contentScale) private var scale

    var body: some View {
        LazyVGrid(
            columns: columns, alignment: .leading, spacing: SectionGridMetrics.rowSpacing * scale
        ) {
            ForEach(0..<18, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: NativeTheme.cardRadius)
                        .fill(NativeTheme.surface)
                        .aspectRatio(style.aspectRatio, contentMode: .fit)
                    GeometryReader { proxy in
                        VStack(alignment: .leading, spacing: 8) {
                            RoundedRectangle(cornerRadius: 3).fill(NativeTheme.surface)
                                .frame(width: proxy.size.width * 0.7, height: 10)
                            RoundedRectangle(cornerRadius: 3).fill(NativeTheme.surface)
                                .frame(width: proxy.size.width * 0.3, height: 8)
                        }
                    }
                    .frame(height: 26)
                }
            }
        }
        .padding(.horizontal, SectionGridMetrics.gutter * scale)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .accessibilityHidden(true)
        .lightWeaverIdentifier(.sectionLoadingPlaceholder)
    }
}
