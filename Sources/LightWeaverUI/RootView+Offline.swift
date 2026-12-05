import Foundation
import LightWeaverCore
import SwiftUI

extension ApplicationRoute {
    /// Whether the page shows server content, and so gives way to the offline page while the
    /// server can't be reached. Downloads, Settings, Profile and local playback stay.
    var needsServer: Bool {
        switch self {
        case .home, .libraries, .library, .section, .mediaItem, .person, .search,
             .advancedSearch:
            true
        case .downloads, .settings, .profile, .stream, .localPlayback:
            false
        }
    }
}

extension RootView {
    var isOffline: Bool {
        serverProfileModel.status.unreachableReason != nil
    }

    /// Sends requests that never reached the server to the offline state.
    func wireOffline() {
        browse.unreachableReporter = { serverProfileModel.unreachableReport() }
        searchModel.unreachableReporter = { serverProfileModel.unreachableReport() }
        downloads.unreachableReporter = { serverProfileModel.unreachableReport() }
    }

    /// Starts the 15 s retry when the server goes away, stops it when it answers, and tells
    /// Downloads which transfers wait.
    func serverReachabilityChanged() {
        let reachable = !isOffline
        if reachable {
            offlineRetry.stop()
        } else {
            clearPageFailure()
            if !offlineRetry.isRunning {
                offlineRetry.start { await serverProfileModel.retryUnreachable() }
            }
        }
        Task { await downloads.setServerReachable(reachable) }
    }

    /// A detail page keeps its player while video is on screen; the player reports its own
    /// failure there.
    func showsOfflinePage(for route: ApplicationRoute) -> Bool {
        guard isOffline, route.needsServer else { return false }
        if case .mediaItem = route { return !presenter.isPresenting }
        return true
    }

    var offlineDestination: some View {
        let profile = serverProfileModel.activeProfile
        return ServerUnreachableView(
            serverName: Self.serverName(profile),
            address: Self.serverAddress(profile),
            reason: serverProfileModel.status.unreachableReason ?? "",
            available: downloads.availableOffline,
            isRetrying: offlineRetry.isAttempting,
            thumbnailURL: downloads.thumbnailURL(for:),
            onRetry: offlineRetry.retryNow,
            onSwitchServer: { navigation.navigate(to: .profile) },
            onOpenDownloads: { navigation.navigate(to: .downloads) },
            onPlay: { item in
                if let url = downloads.localURL(for: item) { playDownloadedFile(url) }
            }
        )
    }

    /// The server's own name, or its host when it never told us one.
    static func serverName(_ profile: SavedCredentials?) -> String {
        if let name = profile?.serverName, !name.isEmpty { return name }
        return URL(string: profile?.serverURL ?? "")?.host() ?? "the server"
    }

    /// "media.home.lan:8096": the host and port that didn't answer.
    static func serverAddress(_ profile: SavedCredentials?) -> String {
        guard let raw = profile?.serverURL, let url = URL(string: raw), let host = url.host()
        else { return profile?.serverURL ?? "The server" }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}
