import SwiftUI

/// A page that has nothing to show: a glyph, a title and a line of explanation, in the
/// same `ContentUnavailableView` style as the library's empty and error states.
struct NativeUnavailableState: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
            } icon: {
                Image(systemName: systemImage)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(NativeTheme.text3)
            }
        } description: {
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
        }
        .padding(.bottom, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NativeTheme.window)
    }
}
