import SwiftUI

/// The bar's glass search capsule: magnifier, text, a clear button once there is text, and
/// the advanced-search button, tinted while advanced search is open.
struct ShellSearchField: View {
    @Binding var text: String
    let isAdvancedSearchOpen: Bool
    let focus: FocusState<Bool>.Binding
    let onSubmit: () -> Void
    let onAdvancedSearch: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(NativeTheme.text2)
                .accessibilityHidden(true)
            TextField(
                "Search", text: $text, prompt: Text("Search").foregroundStyle(NativeTheme.text3)
            )
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text)
                .focused(focus)
                .onSubmit(onSubmit)
                .lightWeaverIdentifier(.shellSearch)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                        .accessibilityLabel("Clear search")
                }
                .buttonStyle(SearchAccessoryButtonStyle(shape: .circle))
                .lightWeaverIdentifier(.shellSearchClear)
            }
            Button(action: onAdvancedSearch) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 26)
                    .contentShape(RoundedRectangle(cornerRadius: 13))
                    .accessibilityLabel("Advanced Search")
            }
            .buttonStyle(SearchAccessoryButtonStyle(shape: .rounded, isOn: isAdvancedSearchOpen))
            .accessibilityAddTraits(isAdvancedSearchOpen ? .isSelected : [])
            .lightWeaverIdentifier(.shellAdvancedSearch)
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: NativeTheme.searchFieldHeight)
        .frame(minWidth: NativeTheme.searchFieldMinimumWidth, maxWidth: .infinity)
        .frostedGlass(in: Capsule())
        .overlay {
            if focus.wrappedValue {
                Capsule()
                    .stroke(NativeTheme.focusRing, lineWidth: NativeTheme.focusRingWidth)
                    .padding(-NativeTheme.focusRingWidth / 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct SearchAccessoryButtonStyle: ButtonStyle {
    enum Shape { case circle, rounded }

    let shape: Shape
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        SearchAccessoryButtonBody(configuration: configuration, shape: shape, isOn: isOn)
    }
}

private struct SearchAccessoryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let shape: SearchAccessoryButtonStyle.Shape
    let isOn: Bool
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(isOn ? NativeTheme.text : NativeTheme.text2)
            .background(fill, in: RoundedRectangle(cornerRadius: shape == .circle ? 11 : 13))
            .onHover { isHovered = $0 }
    }

    private var fill: Color {
        if configuration.isPressed { return NativeTheme.press }
        if isOn { return NativeTheme.selection }
        return isHovered ? NativeTheme.hover : .clear
    }
}
