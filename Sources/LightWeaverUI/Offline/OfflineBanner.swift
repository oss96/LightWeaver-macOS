import SwiftUI

/// The yellow strip under the bar while the server can't be reached. It can't be closed
/// and leaves by itself when the server answers.
struct OfflineBanner: View {
    let retry: OfflineRetryModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(NativeTheme.warning)
                .accessibilityHidden(true)
            Text("""
                \(Text("Offline.").fontWeight(.semibold)) \
                \(Text(Self.status(retry)).foregroundStyle(NativeTheme.text2))
                """)
                .font(.system(size: 13))
                .monospacedDigit()
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(minHeight: 44)
        .background(NativeTheme.offlineBannerFill, in: shape)
        .overlay { shape.strokeBorder(NativeTheme.offlineBannerBorder, lineWidth: 0.5) }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
        .lightWeaverIdentifier(.offlineBanner)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: NativeTheme.offlineBannerRadius)
    }

    /// "Retrying every 15 s · next attempt in 9 s", or "trying now" while an attempt runs.
    static func status(_ retry: OfflineRetryModel) -> String {
        let every = "Retrying every \(OfflineRetryModel.interval) s"
        guard let seconds = retry.secondsUntilNextAttempt else { return "\(every) · trying now…" }
        return "\(every) · next attempt in \(seconds) s"
    }
}
