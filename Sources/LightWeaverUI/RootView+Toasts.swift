import Foundation
import LightWeaverCore

extension RootView {
    /// Sends toasts to the player's dim notice while video is on screen, and reloads the
    /// current page after a confirmed watched or favourite change.
    func wireToasts() {
        toasts.overVideo = { [presenter] message in
            guard presenter.isPresenting, let osd = presenter.osdModel else { return false }
            osd.showNotice(message, for: .seconds(3))
            return true
        }
        mediaActions.onUserStateConfirmed = { _ in
            Task { await reloadAfterUserStateChange() }
        }
    }

    func reportRequestFailure(_ message: String) {
        toasts.show(.error, message, key: Self.requestFailureKey)
    }

    func clearRequestFailure() {
        toasts.close(key: Self.requestFailureKey)
    }

    /// Reports a page that failed to load with Retry for that page.
    func reportBrowseFailure(_ message: String?) {
        PageFailureToast(toasts: toasts).report(
            message,
            on: navigation.currentFrame,
            current: { navigation.currentFrame },
            reload: { await loadBrowse(route: $0) }
        )
    }

    /// Closes the page-load error toast when its page or account is left.
    func clearPageFailure() {
        PageFailureToast(toasts: toasts).clear()
    }

    private func reloadAfterUserStateChange() async {
        switch navigation.currentFrame.route {
        case .home:
            await loadBrowse(route: .home)
        case .libraries, .library:
            await applyBrowseFilters(browse.filters)
        default:
            break
        }
    }

    private static var requestFailureKey: String { "request" }
}
