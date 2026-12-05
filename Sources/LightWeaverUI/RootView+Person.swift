import LightWeaverCore
import SwiftUI

extension RootView {
    /// Opens an item's page: a person's own page for cast and crew, the detail page otherwise.
    func openItem(_ item: MediaItem) {
        navigation.navigate(to: .opening(item))
    }

    func personDestination(route: PersonRoute, frameID: UUID) -> some View {
        PersonView(
            model: personModel(route: route, frameID: frameID),
            onOpenItem: openItem,
            onPlayItem: openFixtureItem,
            cardActionHandler: handleCardAction
        )
        .id(searchProfileGeneration)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.shellDestination)
    }

    /// One model per page and profile, so the picked role and order survive leaving the
    /// page or losing the server.
    private func personModel(route: PersonRoute, frameID: UUID) -> PersonModel {
        let key = personKey
        if let model: PersonModel = navigation.frameValue(key, for: frameID) { return model }
        let model = PersonModel(
            personID: route.id,
            name: route.name,
            service: DiagnosticMediaFixtures.isEnabled ? nil : jellyfinService
        )
        model.unreachableReporter = { serverProfileModel.unreachableReport() }
        navigation.setFrameValue(model, key, for: frameID)
        return model
    }

    var personKey: String { "person.\(searchProfileGeneration)" }

    /// Keeps every person page's credits in step with watched and favourite changes the
    /// server confirmed on another page.
    func wirePersonPages() {
        mediaActions.onAuthoritativeUserState = { item in
            let models: [PersonModel] = navigation.frameValues(personKey)
            for model in models { model.adoptUserState(of: item) }
        }
    }

    /// Stops the person pages still loading for a profile that was replaced.
    func cancelPersonPages() {
        let old: [PersonModel] = navigation.frameValues(personKey)
        for model in old { model.cancel() }
    }
}
