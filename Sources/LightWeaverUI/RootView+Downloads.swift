import Foundation
import LightWeaverCore

extension RootView {
    func playProgressiveDownload(_ item: DownloadItem) {
        navigation.navigate(to: .localPlayback(LocalPlaybackRoute(
            title: item.title, source: .download(id: item.id)
        )))
    }

    func playDownloadedFile(_ url: URL) {
        let title = downloads.items.first { downloads.localURL(for: $0) == url }?.title
        navigation.navigate(to: .localPlayback(LocalPlaybackRoute(
            title: title ?? url.deletingPathExtension().lastPathComponent, source: .file(url)
        )))
    }

    func startLocalPlayback(_ route: LocalPlaybackRoute) {
        switch route.source {
        case .file(let url):
            do {
                try presenter.prepare(
                    url: url,
                    title: route.title,
                    settings: settingsModel.settings,
                    deferInlineLoad: true
                )
                presenter.osdModel?.onToggleFullScreen = toggleInlineFullScreen
                clearRequestFailure()
            } catch {
                reportRequestFailure(
                    "Couldn’t play \(route.title): \(error.localizedDescription)"
                )
            }
        case .download(let id):
            guard let item = downloads.items.first(where: { $0.id == id }) else {
                reportRequestFailure("This download no longer exists.")
                return
            }
            playbackTask?.cancel()
            playbackTask = Task {
                do {
                    let source = try await downloads.progressiveSource(for: item)
                    try Task.checkCancellation()
                    try presenter.prepare(
                        download: source,
                        title: item.title,
                        settings: settingsModel.settings,
                        deferInlineLoad: true
                    )
                    presenter.osdModel?.onToggleFullScreen = toggleInlineFullScreen
                    clearRequestFailure()
                } catch {
                    if !Task.isCancelled {
                        reportRequestFailure(
                            "Couldn’t play this download: \(error.localizedDescription)"
                        )
                    }
                }
            }
        }
    }
}
