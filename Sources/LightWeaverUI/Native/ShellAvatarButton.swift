import SwiftUI

/// The 32 pt profile circle at the bar's trailing end: the user's initials, or a person
/// glyph when nobody is signed in. Ringed while the profile page is showing.
struct ShellAvatarButton: View {
    let userName: String?
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(NativeTheme.avatarGradient)
                if let initials = Self.initials(for: userName) {
                    Text(initials)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(width: NativeTheme.avatarSize, height: NativeTheme.avatarSize)
            .overlay {
                if isOpen {
                    Circle()
                        .stroke(Color.white.opacity(0.7), lineWidth: 2)
                        .padding(-1)
                }
            }
            .contentShape(Circle())
            .contentShape(.focusEffect, Circle())
        }
        .buttonStyle(AvatarButtonStyle())
        .accessibilityLabel(userName.map { "Profile, \($0)" } ?? "Profile")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .lightWeaverIdentifier(.shellProfile)
    }

    /// Up to two initials from the user's name: "Mara Kim" is "MK", "fixture" is "F".
    static func initials(for name: String?) -> String? {
        let words = (name ?? "")
            .split(whereSeparator: { $0.isWhitespace || $0 == "." || $0 == "_" || $0 == "-" })
        let letters = words.prefix(2).compactMap(\.first).map { String($0).uppercased() }
        return letters.isEmpty ? nil : letters.joined()
    }
}

private struct AvatarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}
