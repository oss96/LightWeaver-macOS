import LightWeaverCore
import SwiftUI

/// Chooses the version and quality of a new download.
public struct DownloadPickerView: View {
    /// The sheet's width; a long version name truncates inside it.
    static let width: CGFloat = 460

    private let model: DownloadsModel
    @Environment(\.dismiss) private var dismiss

    public init(model: DownloadsModel) { self.model = model }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Download \(model.pickerItem?.name ?? "media")")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(2)
                Spacer()
                Button("Close") {
                    model.isPickerPresented = false
                    dismiss()
                }
                .glassButtonStyle()
                .keyboardShortcut(.cancelAction)
            }
            if model.sources.count > 1 {
                HStack(spacing: 10) {
                    Text("Version")
                        .foregroundStyle(NativeTheme.text2)
                        .fixedSize()
                    Picker(
                        "Version",
                        selection: Binding(
                            get: { model.selectedSourceID ?? "" },
                            set: { value in Task { await model.selectSource(value) } }
                        )
                    ) {
                        ForEach(model.sources) { source in Text(source.label).tag(source.id) }
                    }
                    .glassPopUpStyle(truncates: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lightWeaverIdentifier(.downloadsVersionPicker)
                }
                .font(.system(size: 13))
            }
            content
        }
        .padding(20)
        .frame(width: Self.width, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .background(NativeTheme.window)
        .foregroundStyle(NativeTheme.text)
        .keyboardFocusRings()
        .dismissesOnOutsideClick { model.isPickerPresented = false }
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.downloadsPicker)
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoadingOptions {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading download options…")
                    .foregroundStyle(NativeTheme.text2)
            }
            .font(.system(size: 13))
        } else if let error = model.errorMessage {
            Text(error)
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
            if let item = model.pickerItem {
                Button("Retry") { Task { await model.prepare(item) } }
                    .glassButtonStyle()
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Quality")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NativeTheme.text2)
                    .padding(.horizontal, 4)
                VStack(spacing: 6) {
                    ForEach(Array(model.options.enumerated()), id: \.offset) { index, option in
                        QualityRow(title: option.label) {
                            Task { await model.start(option) }
                        }
                        .lightWeaverIdentifier(.downloadsQuality(index))
                    }
                }
            }
        }
    }
}

/// A quality choice as a full-width glass button, the download glyph trailing.
private struct QualityRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer(minLength: 12)
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(NativeTheme.text2)
            }
            .frame(maxWidth: .infinity)
        }
        .glassButtonStyle()
        .controlSize(.large)
    }
}
