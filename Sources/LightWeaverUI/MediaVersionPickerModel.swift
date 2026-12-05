import Foundation
import LightWeaverCore
import Observation

@MainActor
@Observable
final class MediaVersionPickerModel {
    private(set) var choices: [MediaSourceChoice] = []
    private(set) var itemID: String?
    private(set) var error: String?
    private var generation = 0

    func load(itemID: String, service: any JellyfinPlaybackServicing) async {
        generation += 1
        let current = generation
        self.itemID = itemID
        choices = []
        error = nil
        do {
            let loaded = try await service.mediaSources(itemID: itemID)
            guard current == generation, !Task.isCancelled else { return }
            choices = loaded
        } catch {
            guard current == generation, !Task.isCancelled else { return }
            self.error = "Could not load media versions. Try opening this item again."
        }
    }
}
