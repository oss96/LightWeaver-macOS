import SwiftUI

/// Live playback statistics sampled from mpv every second while open, plus the server's
/// media summary behind a disclosure. ⌘I toggles it.
struct PlayerInfoFlyout: View {
    let model: PlayerOsdModel
    var maxHeight: CGFloat = 360
    @State private var showsMediaInfo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Playback info")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NativeTheme.osdText)
                Spacer()
                Text("updates every second")
                    .font(.system(size: 11.5))
                    .foregroundStyle(NativeTheme.osdText3)
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 4)

            OsdScrollingList(model: model, maxHeight: maxHeight) {
                ForEach(model.liveStats, id: \.label) { row in
                    OsdInfoRow(label: row.label, value: row.value)
                }
                if !model.mediaInfoRows.isEmpty {
                    Button { showsMediaInfo.toggle() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .rotationEffect(.degrees(showsMediaInfo ? 90 : 0))
                            Text("Media info")
                                .font(.system(size: 12.5, weight: .semibold))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(NativeTheme.osdText2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(OsdFlyoutRowStyle())
                    .padding(.top, 6)
                    if showsMediaInfo {
                        ForEach(model.mediaInfoRows, id: \.self) { row in
                            OsdInfoRow(label: row.label, value: row.value)
                        }
                    }
                }
            }
            .padding(.bottom, 4)
        }
        .osdFlyoutSurface(width: 440)
        .task {
            while !Task.isCancelled {
                model.refreshLiveStats()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .lightWeaverIdentifier(.playerInfoFlyout)
    }
}
