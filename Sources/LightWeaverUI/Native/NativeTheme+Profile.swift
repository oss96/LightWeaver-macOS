import SwiftUI

/// Profile page and sign-in sheet tokens from `11 Profile Menu.dc.html` and
/// `12 Login.dc.html`: 34 pt fields, an inline error ring, and the Quick Connect code cells.
extension NativeTheme {
    static let profileAvatarSize: CGFloat = 44
    static let profileContentWidth: CGFloat = 680
    static let serverTileSize: CGFloat = 34
    static let serverTileRadius: CGFloat = 8

    static let signInContentWidth: CGFloat = 400
    static let signInPadding: CGFloat = 28
    static let signInSectionGap: CGFloat = 20
    static let signInButtonHeight: CGFloat = 32
    static let fieldHeight: CGFloat = 34
    static let fieldRadius: CGFloat = 8
    static let fieldErrorRing = Color(rgb: 0xFF6961, opacity: 0.35)
    static let fieldErrorRingWidth: CGFloat = 3

    static let codeCellSize = CGSize(width: 42, height: 56)
    static let codeCellGap: CGFloat = 6
    static let codeGroupGap: CGFloat = 22
}

/// A sign-in button title at the design's 32 pt height and 13.5 pt size, inside a glass
/// button.
struct SignInButtonLabel: View {
    let title: String
    var isPrimary = true

    var body: some View {
        Text(title)
            .font(.system(size: 13.5, weight: isPrimary ? .semibold : .regular))
            .padding(.horizontal, 8)
            .frame(minHeight: NativeTheme.signInButtonHeight)
    }
}

/// The square server glyph that leads a saved-server row.
struct ServerTile: View {
    var body: some View {
        Image(systemName: "server.rack")
            .font(.system(size: 15))
            .foregroundStyle(NativeTheme.text2)
            .frame(width: NativeTheme.serverTileSize, height: NativeTheme.serverTileSize)
            .background(
                NativeTheme.surface2,
                in: RoundedRectangle(cornerRadius: NativeTheme.serverTileRadius)
            )
            .accessibilityHidden(true)
    }
}
