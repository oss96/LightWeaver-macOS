import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

/// A window that reports itself key without being ordered on screen, so SwiftUI places
/// keyboard focus in it the way it does in the frontmost window.
private final class OffscreenKeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

@MainActor
@Suite("Window bar keyboard focus")
struct ShellKeyboardFocusTests {
    /// The control that holds keyboard focus once the bar has settled.
    @MainActor
    private final class FocusRecord {
        var control: ShellControl?
    }

    private struct BarHost: View {
        let focused: ShellControl?
        let record: FocusRecord
        @FocusState private var focus: ShellControl?

        var body: some View {
            HStack(spacing: 8) {
                HistoryGlassControl(
                    canGoBack: true, canGoForward: true, onBack: {}, onForward: {}, focus: $focus
                )
                LibrariesNavGroup(
                    libraries: [],
                    currentRoute: .search(query: ""),
                    onHome: {},
                    onSelectLibrary: { _ in },
                    onShowLibraries: {},
                    focus: $focus
                )
                ShellActionsGroup(
                    currentRoute: .search(query: ""),
                    queueCount: 0,
                    onDownloads: {},
                    onQueue: {},
                    syncPlay: SyncPlayModel(),
                    canCreateSyncPlay: true,
                    onCreateSyncPlay: {},
                    onSettings: {},
                    focus: $focus
                )
                ShellAvatarButton(userName: "Mara Kim", isOpen: false) {}
                .focused($focus, equals: .profile)
            }
            .padding(10)
            .background(NativeTheme.window)
            .onAppear { focus = focused }
            .onChange(of: focus, initial: true) { record.control = focus }
        }
    }

    private func window(width: CGFloat, height: CGFloat, content: NSView) -> NSWindow {
        let window = OffscreenKeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = content
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        return window
    }

    /// The control holding keyboard focus after asking the bar to focus `control`.
    private func settledFocus(asking control: ShellControl) -> ShellControl? {
        let record = FocusRecord()
        let host = NSHostingView(rootView: BarHost(focused: control, record: record))
        let window = window(width: 900, height: 80, content: host)
        defer { window.close() }
        return record.control
    }

    /// The ring itself is the system focus effect, which an offscreen snapshot does not draw;
    /// this checks every bar control can hold keyboard focus for it to ring.
    @Test(
        "Every bar control takes keyboard focus",
        .enabled("Keyboard navigation is on") {
            await MainActor.run { NSApplication.shared.isFullKeyboardAccessEnabled }
        },
        arguments: [
            ShellControl.back, .forward, .home, .libraries,
            .downloads, .queue, .syncPlay, .settings, .profile,
        ]
    )
    func everyControlTakesFocus(control: ShellControl) {
        #expect(settledFocus(asking: control) == control)
    }

    private struct SearchHost: View {
        let navigation: ApplicationNavigationModel
        @State private var text = ""
        @FocusState private var isFocused: Bool

        var body: some View {
            ShellSearchField(
                text: $text,
                isAdvancedSearchOpen: false,
                focus: $isFocused,
                onSubmit: {},
                onAdvancedSearch: {}
            )
            .searchFocus($isFocused, mirroredBy: navigation)
            .frame(width: 400, height: 60)
        }
    }

    @Test("Search focus set by an assistive app, with no key or click, is kept")
    func accessibilityFocusReachesTheSearchField() throws {
        let navigation = ApplicationNavigationModel()
        let host = NSHostingView(rootView: SearchHost(navigation: navigation))
        let window = window(width: 400, height: 60, content: host)
        defer { window.close() }
        let field = try #require(
            descendants(of: host).compactMap { $0 as? NSTextField }.first { $0.isEditable }
        )

        field.setAccessibilityFocused(true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        #expect(NSApp.currentEvent == nil)
        #expect(navigation.isSearchFieldFocused)
        #expect((window.firstResponder as? NSTextView)?.isFieldEditor == true)
    }

    @Test("Asking the navigation model to focus search focuses the field")
    func searchRequestFocusesTheField() {
        let navigation = ApplicationNavigationModel()
        let host = NSHostingView(rootView: SearchHost(navigation: navigation))
        let window = window(width: 400, height: 60, content: host)
        defer { window.close() }

        navigation.focusSearchField()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        #expect((window.firstResponder as? NSTextView)?.isFieldEditor == true)
    }

    private func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }
}
