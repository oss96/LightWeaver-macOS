import SwiftUI

/// Filters that match nothing: names the active filters and offers to clear them.
struct LibraryFilteredEmptyState: View {
    let noun: LibraryItemNoun
    let summary: String
    let onClear: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No \(noun.plural) match these filters")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
            } icon: {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(NativeTheme.text3)
            }
        } description: {
            Text(summary)
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
        } actions: {
            Button("Clear filters", action: onClear)
                .glassButtonStyle(prominent: true)
                .lightWeaverIdentifier(.libraryClearFilters)
        }
        .padding(.bottom, 80)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.libraryEmptyState)
    }
}

/// A library with nothing in it at all, which only the server can change.
struct LibraryEmptyState: View {
    let dashboardURL: URL?

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("This library is empty")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
            } icon: {
                Image(systemName: "film.stack")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(NativeTheme.text3)
            }
        } actions: {
            if let dashboardURL {
                Link("Open the server dashboard", destination: dashboardURL)
                    .font(.system(size: 13))
                    .foregroundStyle(NativeTheme.text)
                    .lightWeaverIdentifier(.libraryDashboardLink)
            }
        }
        .padding(.bottom, 80)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.libraryEmptyState)
    }
}

/// The first page failed, so there is nothing to show but the reason and a retry.
struct LibraryErrorState: View {
    let message: String
    let onRetry: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("The library could not be loaded")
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
                    .lightWeaverIdentifier(.libraryRetry)
            }
        }
        .padding(.bottom, 80)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.libraryErrorState)
    }
}

/// A later page failed under items already shown.
struct LibraryPageErrorRow: View {
    let message: String
    let onRetry: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
            if let onRetry {
                Button("Try again", action: onRetry)
                    .lightWeaverIdentifier(.libraryRetry)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.libraryErrorState)
    }
}
