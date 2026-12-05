import Foundation

/// The error toast for a page that failed to load. Retry reloads that page only, and the
/// toast leaves as soon as another page is shown.
@MainActor
struct PageFailureToast {
    static let key = "browse"

    let toasts: ToastCenter

    /// Shows `message` for `frame` with Retry, or clears the toast once the page loaded.
    /// Library pages show their error in place of the grid, so they get no toast.
    func report(
        _ message: String?,
        on frame: ApplicationNavigationFrame,
        current: @escaping @MainActor () -> ApplicationNavigationFrame,
        reload: @escaping @MainActor (ApplicationRoute) async -> Void
    ) {
        guard let message, !Self.showsErrorInPlace(frame.route) else {
            clear()
            return
        }
        toasts.show(
            .error,
            message,
            action: ToastAction("Retry") { [toasts] in
                let clearings = toasts.clearings(forKey: Self.key)
                Task {
                    guard current().id == frame.id,
                          toasts.clearings(forKey: Self.key) == clearings
                    else { return }
                    await reload(frame.route)
                }
            },
            key: Self.key
        )
    }

    func clear() {
        toasts.close(key: Self.key)
    }

    private static func showsErrorInPlace(_ route: ApplicationRoute) -> Bool {
        switch route {
        case .libraries, .library, .section: true
        default: false
        }
    }
}
