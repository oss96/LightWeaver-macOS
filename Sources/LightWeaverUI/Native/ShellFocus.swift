import AppKit
import SwiftUI

/// Takes keyboard focus away from the search field, or out of the window entirely, when
/// the page changes or the window first appears.
enum ShellFocus {
    /// Leaves the window with no first responder, so nothing shows a focus ring until the
    /// user presses Tab or clicks a control.
    @MainActor
    static func clearWindowFocus(anchor: WindowAnchorReference) {
        anchor.view?.window?.makeFirstResponder(nil)
    }

    /// Drops first responder from the search field's editor, so keys reach the page again.
    @MainActor
    static func resign(field anchor: WindowAnchorReference) {
        guard let view = anchor.view, let window = view.window,
              let editor = window.firstResponder as? NSTextView, editor.isFieldEditor
        else { return }
        let fieldRect = view.convert(view.bounds, to: nil)
        let editorRect = editor.convert(editor.bounds, to: nil)
        guard fieldRect.intersects(editorRect) else { return }
        window.makeFirstResponder(nil)
    }
}

/// Keeps the search field's focus and the navigation model's flag in step both ways, so ⌘F
/// focuses the field and focus from any source, VoiceOver included, reaches the model.
private struct SearchFocusMirror: ViewModifier {
    let focus: FocusState<Bool>.Binding
    let navigation: ApplicationNavigationModel

    func body(content: Content) -> some View {
        content
            .onChange(of: navigation.isSearchFieldFocused) { _, focused in
                focus.wrappedValue = focused
            }
            .onChange(of: focus.wrappedValue) { _, focused in
                navigation.isSearchFieldFocused = focused
            }
    }
}

extension View {
    func searchFocus(
        _ focus: FocusState<Bool>.Binding, mirroredBy navigation: ApplicationNavigationModel
    ) -> some View {
        modifier(SearchFocusMirror(focus: focus, navigation: navigation))
    }
}
