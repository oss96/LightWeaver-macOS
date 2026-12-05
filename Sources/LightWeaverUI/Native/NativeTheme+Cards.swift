import SwiftUI

/// Detail-page text sizes of the native design at a 1440 pt window.
enum NativeTextStyle {
    case pageTitle
    case sectionHeading
    case body
    case label

    var size: CGFloat {
        switch self {
        case .pageTitle: 22
        case .sectionHeading: 15
        case .body: 13
        case .label: 12
        }
    }

    var weight: Font.Weight {
        switch self {
        case .pageTitle: .bold
        case .sectionHeading: .semibold
        case .body, .label: .regular
        }
    }
}

extension View {
    /// The detail-page text style, grown by the page's content scale.
    func nativeFont(_ style: NativeTextStyle) -> some View {
        scaledFont(size: style.size, weight: style.weight)
    }
}
