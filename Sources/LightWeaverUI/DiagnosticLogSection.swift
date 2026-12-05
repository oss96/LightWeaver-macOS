import AppKit
import LightWeaverCore
import SwiftUI

/// The recent-log block in Settings › Diagnostics: filter, level, the monospaced log, and
/// Copy Redacted, Clear and Export.
public struct DiagnosticLogSection: View {
    @Bindable private var model: DiagnosticLogModel

    public init(model: DiagnosticLogModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SettingsSearchField(
                    text: $model.searchText,
                    prompt: "Filter log",
                    identifier: .settingsLogsFilter
                )
                .frame(maxWidth: 260)
                Spacer(minLength: 0)
                GlassSegmentedPicker(
                    title: "Log level filter",
                    selection: $model.selectedLevel,
                    segments: [
                        GlassSegment(value: nil, title: "All"),
                        GlassSegment(value: .info, title: "Info+"),
                        GlassSegment(value: .warning, title: "Warn+"),
                        GlassSegment(value: .error, title: "Error"),
                    ]
                )
                .lightWeaverIdentifier(.settingsLogsLevelPicker)
            }

            if let status = model.statusMessage {
                Text(status)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
            }

            logBox

            SettingsFooter {
                Button("Copy Redacted") {
                    model.copyRedactedToClipboard()
                }
                .glassButtonStyle()
                .lightWeaverIdentifier(.settingsLogsCopyButton)

                Button("Clear") {
                    model.clear()
                }
                .glassButtonStyle()
                .lightWeaverIdentifier(.settingsLogsClearButton)

                Button("Export…") {
                    promptExportFile()
                }
                .glassButtonStyle(prominent: true)
                .lightWeaverIdentifier(.settingsLogsExportButton)
            }
        }
        .task { await model.followUpdates() }
    }

    private var logBox: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 2) {
                if model.entries.isEmpty {
                    Text("No log lines match.")
                        .font(.system(size: 12))
                        .foregroundStyle(NativeTheme.text3)
                } else {
                    ForEach(model.entries) { entry in
                        logLine(entry)
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
        }
        .frame(minHeight: 180, maxHeight: 320)
        .background(
            NativeTheme.logFill, in: RoundedRectangle(cornerRadius: NativeTheme.groupRadius)
        )
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.groupRadius)
                .strokeBorder(NativeTheme.logBorder, lineWidth: 0.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: NativeTheme.groupRadius))
        .lightWeaverIdentifier(.settingsLogsList)
    }

    private func logLine(_ entry: DiagnosticLogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(entry.formattedTimestamp)
                .foregroundStyle(NativeTheme.text3)
            Text(Self.levelLabel(entry.level))
                .foregroundStyle(Self.levelColor(entry.level))
                .frame(width: 44, alignment: .leading)
            Text(entry.category)
                .foregroundStyle(NativeTheme.text2)
            Text(entry.message)
                .foregroundStyle(NativeTheme.logText)
                .textSelection(.enabled)
        }
        .font(.system(size: 11.5, design: .monospaced))
        .lineLimit(1)
        .fixedSize()
    }

    static func levelLabel(_ level: DiagnosticLogLevel) -> String {
        switch level {
        case .debug: "DEBUG"
        case .info: "INFO"
        case .warning: "WARN"
        case .error: "ERROR"
        }
    }

    private static func levelColor(_ level: DiagnosticLogLevel) -> Color {
        switch level {
        case .debug: NativeTheme.text3
        case .info: NativeTheme.text2
        case .warning: NativeTheme.warning
        case .error: NativeTheme.danger
        }
    }

    private func promptExportFile() {
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.plainText]
        savePanel.canCreateDirectories = true
        let stamp = Int(Date().timeIntervalSince1970)
        savePanel.nameFieldStringValue = "lightweaver-\(stamp).log"

        if let window = NSApplication.shared.keyWindow {
            savePanel.beginSheetModal(for: window) { response in
                if response == .OK, let url = savePanel.url {
                    try? model.exportToFile(at: url)
                }
            }
        } else {
            let response = savePanel.runModal()
            if response == .OK, let url = savePanel.url {
                try? model.exportToFile(at: url)
            }
        }
    }
}

/// Settings › Diagnostics: the log level, engine facts, and the recent log.
struct SettingsDiagnosticsSection: View {
    @Bindable var settingsModel: AppSettingsModel
    let logModel: DiagnosticLogModel
    var filter = SettingsRowFilter.all

    var body: some View {
        SettingsGroupStack(
            groups: SettingsCatalog.groups(for: .diagnostics),
            filter: filter,
            row: { row($0) }
        )
    }

    @ViewBuilder
    private func row(_ row: SettingsRow) -> some View {
        switch row {
        case .logLevel:
            SettingsRowView(
                title: row.title,
                detail: "Verbose adds request, cache and player detail without personal content",
                query: filter.query
            ) {
                Picker("", selection: $settingsModel.settings.diagnosticsRecording) {
                    ForEach(DiagnosticRecording.allCases, id: \.self) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }
                .settingsMenuPicker(row.title)
                .lightWeaverIdentifier(.settingsLogsRecordingPicker)
            }
        case .videoEngine:
            valueRow(row, value: "mpv 0.38+ (gpu-next + MoltenVK)")
        case .hardwareDecoder:
            valueRow(row, value: "Apple VideoToolbox (arm64)")
        case .colorOutput:
            valueRow(row, value: "Rec.2100 PQ / Extended Range")
        case .appVersion:
            valueRow(row, value: LightWeaver.version)
        case .logViewer:
            DiagnosticLogSection(model: logModel)
        default:
            EmptyView()
        }
    }

    private func valueRow(_ row: SettingsRow, value: String) -> some View {
        SettingsRowView(title: row.title, query: filter.query) {
            Text(value)
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(NativeTheme.text2)
                .textSelection(.enabled)
        }
    }
}
