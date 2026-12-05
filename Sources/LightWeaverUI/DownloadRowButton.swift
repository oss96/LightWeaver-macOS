import SwiftUI

/// The row's glass buttons: an icon alone, an icon with a label, or the accent Play.
struct DownloadRowButton: View {
    enum Kind { case icon, labelled, primary }

    let title: String
    let systemImage: String
    let kind: Kind
    let isMuted: Bool
    let action: () -> Void

    init(
        _ title: String,
        systemImage: String,
        kind: Kind = .icon,
        isMuted: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.kind = kind
        self.isMuted = isMuted
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                if kind != .icon {
                    Text(title).font(.system(size: 12.5))
                }
            }
            .foregroundStyle(isMuted && kind != .primary ? NativeTheme.text2 : NativeTheme.text)
        }
        .glassButtonStyle(prominent: kind == .primary)
        .help(kind == .icon ? title : "")
        .accessibilityLabel(title)
    }
}
