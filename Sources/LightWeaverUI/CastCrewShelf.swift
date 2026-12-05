import LightWeaverCore
import SwiftUI

/// The detail page's cast and crew: a row of 3:4 person cards with the name and role below.
public struct CastCrewShelf: View {
    private let people: [PersonEntry]
    private let onSelectPerson: ((PersonEntry) -> Void)?
    private let onSeeAll: (() -> Void)?

    public init(
        people: [PersonEntry],
        onSelectPerson: ((PersonEntry) -> Void)? = nil,
        onSeeAll: (() -> Void)? = nil
    ) {
        self.people = people
        self.onSelectPerson = onSelectPerson
        self.onSeeAll = onSeeAll
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NativeCardRowMetrics.headingSpacing) {
            header

            if people.isEmpty {
                emptyPlaceholder
            } else {
                NativeCardRow(
                    items: people,
                    cardWidth: NativeCardRowMetrics.personWidth,
                    gutter: 0
                ) { person in
                    personCard(person)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.mediaItemCastShelf)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Cast & Crew")
                .nativeFont(.sectionHeading)
                .foregroundStyle(NativeTheme.text)

            Spacer()

            if let onSeeAll, !people.isEmpty {
                NativeSeeAllButton(identifier: .mediaItemCastSeeAll, action: onSeeAll)
            }
        }
    }

    private var emptyPlaceholder: some View {
        Text("No cast or crew information available")
            .nativeFont(.label)
            .foregroundStyle(NativeTheme.text3)
            .padding(.vertical, 8)
    }

    private func personCard(_ person: PersonEntry) -> some View {
        MediaCard(
            model: Self.cardModel(for: person),
            artworkStyle: .person,
            actions: MediaCardActions(open: { onSelectPerson?(person) }),
            identifiers: MediaCardAccessibilityIdentifiers(
                root: AccessibilityIdentifier(rawValue: "mediaItem.cast.\(person.id)")
            )
        )
    }

    static func cardModel(for person: PersonEntry) -> MediaCardModel {
        MediaCardModel(
            id: person.id,
            title: person.name,
            subtitle: person.roleDisplay,
            artworkURL: person.imageURL,
            isPlayable: false,
            supportsUserState: false
        )
    }
}
