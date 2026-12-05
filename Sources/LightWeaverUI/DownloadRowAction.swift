import Foundation
import LightWeaverCore

/// One button a download row offers. The row draws exactly `available(for:in:)`, in order.
enum DownloadRowAction: Equatable {
    case play(URL)
    case playWhileDownloading
    case pause
    case cancel
    case retry
    case resume
    case delete

    /// The name in the button's accessibility identifier, which the UI tests address.
    var identifierName: String {
        switch self {
        case .play, .playWhileDownloading: "play"
        case .pause: "pause"
        case .cancel: "cancel"
        case .retry, .resume: "resume"
        case .delete: "delete"
        }
    }

    /// The buttons for `item`: play when there is something to play, pause and cancel while
    /// it transfers, resume or retry when this profile can continue it, and always delete.
    /// A transfer waiting for an unreachable server offers only Cancel.
    @MainActor
    static func available(
        for item: DownloadItem, in model: DownloadsModel
    ) -> [DownloadRowAction] {
        if model.isWaitingForServer(item) { return [.cancel] }
        var actions: [DownloadRowAction] = []
        if let url = model.localURL(for: item) { actions.append(.play(url)) }
        if model.canPlayProgressively(item) { actions.append(.playWhileDownloading) }
        if [.pending, .downloading].contains(item.status) {
            actions += [.pause, .cancel]
        } else if model.canResume(item) {
            actions.append(item.status == .failed ? .retry : .resume)
        }
        actions.append(.delete)
        return actions
    }

    /// Runs the action on `item`, the download whose row drew it.
    @MainActor
    func perform(
        on item: DownloadItem,
        model: DownloadsModel,
        onPlayLocalFile: (URL) -> Void,
        onPlayDownload: (DownloadItem) -> Void
    ) async {
        switch self {
        case .play(let url): onPlayLocalFile(url)
        case .playWhileDownloading: onPlayDownload(item)
        case .pause: await model.pause(item)
        case .cancel: await model.cancel(item)
        case .retry, .resume: await model.resume(item)
        case .delete: await model.delete(item)
        }
    }
}
