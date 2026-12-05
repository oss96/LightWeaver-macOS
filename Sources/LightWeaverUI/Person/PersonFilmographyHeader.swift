import LightWeaverCore
import SwiftUI

/// The filmography's title, role filter with counts and order. The controls move under the
/// title when the row is too narrow, and the role filter becomes a pop-up when even that
/// row can't hold every role.
struct PersonFilmographyHeader: View {
    @Bindable var model: PersonModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title
                Spacer(minLength: 8)
                controls(segmented: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                title
                controls(segmented: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                title
                controls(segmented: false)
            }
        }
    }

    private var title: some View {
        HStack(spacing: 8) {
            Text("Filmography")
                .scaledFont(size: 18, weight: .semibold)
                .foregroundStyle(NativeTheme.text)
                .accessibilityAddTraits(.isHeader)
            if model.isLoading {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func controls(segmented: Bool) -> some View {
        HStack(spacing: 8) {
            if model.roleCounts.count > 1 {
                if segmented {
                    roleSegments
                } else {
                    rolePicker.glassPopUpStyle()
                }
            }
            sortMenu
        }
        .fixedSize()
    }

    private var rolePicker: some View {
        Picker("Role", selection: Binding(
            get: { model.effectiveRole },
            set: { model.selectedRole = $0 }
        )) {
            Text(roleTitle(nil)).tag(CreditRole?.none)
            ForEach(model.roleCounts, id: \.role) { entry in
                Text(roleTitle(entry.role)).tag(CreditRole?.some(entry.role))
            }
        }
        .labelsHidden()
        .fixedSize()
        .lightWeaverIdentifier(.personRoleFilter)
    }

    private var roleSegments: some View {
        GlassSegmentedPicker(
            title: "Role",
            selection: Binding(get: { model.effectiveRole }, set: { model.selectedRole = $0 }),
            segments: [GlassSegment(value: nil, title: roleTitle(nil))]
                + model.roleCounts.map { GlassSegment(value: $0.role, title: roleTitle($0.role)) }
        )
        .lightWeaverIdentifier(.personRoleFilter)
    }

    private func roleTitle(_ role: CreditRole?) -> String {
        guard let role else { return "All \(model.credits.count)" }
        let count = model.roleCounts.first { $0.role == role }?.count ?? 0
        return "\(role.title) \(count)"
    }

    private var sortMenu: some View {
        Menu {
            Picker("Order", selection: $model.sort) {
                ForEach(PersonCreditSort.allCases) { sort in
                    Text(sort.rawValue).tag(sort)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.sort == .oldest ? "arrow.up" : "arrow.down")
                    .font(.system(size: 12, weight: .medium))
                    .accessibilityHidden(true)
                Text(model.sort.rawValue)
            }
        }
        .glassMenuStyle()
        .accessibilityLabel("Order: \(model.sort.rawValue)")
        .lightWeaverIdentifier(.personSort)
    }
}
