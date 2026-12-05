import AppKit
import SwiftUI

/// The field a sign-in error belongs under, so it reads next to what needs fixing.
enum AddServerErrorField: Equatable {
    case serverURL
    case username
    case password
    case general

    /// Places the model's error message: address problems under the address, a missing
    /// username under Username, a rejected login under Password, anything else at the foot.
    init(message: String) {
        let lowered = message.lowercased()
        if lowered.contains("username or password") {
            self = .password
        } else if lowered.contains("enter a username") {
            self = .username
        } else if Self.addressMarkers.contains(where: lowered.contains) {
            self = .serverURL
        } else {
            self = .general
        }
    }

    /// Places the message within the form for `mode`: an error about a field that form
    /// does not show falls to its foot, so a rejected Quick Connect sign-in still reads.
    init(message: String, in mode: AddServerAuthMode) {
        let field = AddServerErrorField(message: message)
        switch (mode, field) {
        case (.quickConnect, .username), (.quickConnect, .password):
            self = .general
        default:
            self = field
        }
    }

    private static let addressMarkers = [
        "server url", "server not found", "could not connect", "timed out",
        "is this a jellyfin server", "quick connect is not available", "restricted to its stored",
    ]
}

/// A Quick Connect code split for reading aloud: six characters become two groups of three.
enum QuickConnectCodeGroups {
    static func groups(for code: String) -> [String] {
        let characters = Array(code)
        guard characters.count == 6 else { return [code] }
        return [String(characters[..<3]), String(characters[3...])]
    }
}

/// A labelled 32 pt field: the label above, a faint rounded box, an accent focus ring and,
/// when `error` is set, a red ring with the message underneath.
struct SignInField: View {
    enum Kind {
        case text
        case secure
    }

    let label: String
    @Binding var text: String
    let prompt: String
    var kind = Kind.text
    var error: String?
    let identifier: AccessibilityIdentifier
    var onSubmit: () -> Void = {}

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(NativeTheme.text2)
            field
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(NativeTheme.text)
                .focused($isFocused)
                .onSubmit(onSubmit)
                .padding(.horizontal, 10)
                .frame(height: NativeTheme.fieldHeight)
                .background(
                    NativeTheme.fieldFill,
                    in: RoundedRectangle(cornerRadius: NativeTheme.fieldRadius)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: NativeTheme.fieldRadius)
                        .strokeBorder(
                            error == nil ? NativeTheme.fieldBorder : NativeTheme.danger,
                            lineWidth: error == nil ? 0.5 : 1
                        )
                }
                .background {
                    RoundedRectangle(cornerRadius: NativeTheme.fieldRadius)
                        .stroke(ringColor, lineWidth: ringWidth * 2)
                        .opacity(ringWidth > 0 ? 1 : 0)
                }
                .lightWeaverIdentifier(identifier)
            if let error {
                SignInErrorText(message: error)
            }
        }
    }

    @ViewBuilder
    private var field: some View {
        switch kind {
        case .text:
            TextField(label, text: $text, prompt: Text(prompt))
                .labelsHidden()
        case .secure:
            SecureField(label, text: $text, prompt: Text(prompt))
                .labelsHidden()
        }
    }

    private var ringColor: Color {
        error == nil ? NativeTheme.focusRing : NativeTheme.fieldErrorRing
    }

    private var ringWidth: CGFloat {
        if error != nil { return NativeTheme.fieldErrorRingWidth }
        return isFocused ? NativeTheme.focusRingWidth : 0
    }
}

/// The red inline message under a field, with its warning glyph.
struct SignInErrorText: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.system(size: 12.5))
            .foregroundStyle(NativeTheme.danger)
            .fixedSize(horizontal: false, vertical: true)
            .lightWeaverIdentifier(.addServerError)
    }
}

/// The Quick Connect code in large monospaced cells grouped 3+3, with a Copy button.
struct QuickConnectCodeView: View {
    let code: String

    private var codeGroups: [(offset: Int, element: String)] {
        Array(QuickConnectCodeGroups.groups(for: code).enumerated())
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("Your code")
                .font(.system(size: 12.5))
                .foregroundStyle(NativeTheme.text2)
            HStack(spacing: NativeTheme.codeGroupGap) {
                ForEach(codeGroups, id: \.offset) { _, group in
                    HStack(spacing: NativeTheme.codeCellGap) {
                        ForEach(Array(group.enumerated()), id: \.offset) { _, character in
                            Text(String(character))
                                .font(.system(size: 30, weight: .semibold, design: .monospaced))
                                .foregroundStyle(NativeTheme.text)
                                .frame(
                                    width: NativeTheme.codeCellSize.width,
                                    height: NativeTheme.codeCellSize.height
                                )
                                .background(
                                    NativeTheme.surface2,
                                    in: RoundedRectangle(cornerRadius: NativeTheme.fieldRadius)
                                )
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Quick Connect code \(code)")
            .accessibilityValue(code)
            .lightWeaverIdentifier(.addServerQuickConnectCode)

            Text("On a device where you’re signed in, open Quick Connect and enter this code.")
                .font(.system(size: 12.5))
                .foregroundStyle(NativeTheme.text2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 320)

            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Waiting for approval…")
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text3)
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(code, forType: .string)
            } label: {
                Label("Copy code", systemImage: "doc.on.doc")
            }
            .glassButtonStyle()
            .lightWeaverIdentifier(.addServerCopyCodeButton)
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(NativeTheme.box, in: RoundedRectangle(cornerRadius: NativeTheme.boxRadius))
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.boxRadius)
                .strokeBorder(NativeTheme.boxBorder, lineWidth: 0.5)
        }
    }
}
