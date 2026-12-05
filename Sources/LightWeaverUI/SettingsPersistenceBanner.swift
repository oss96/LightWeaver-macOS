import LightWeaverCore
import SwiftUI

public struct SettingsPersistenceBanner: View {
    private let failure: SettingsPersistenceFailure

    public init(failure: SettingsPersistenceFailure) {
        self.failure = failure
    }

    public var title: String {
        switch failure {
        case .unreadable, .readDenied:
            "Saved settings could not be read"
        case .unwritable:
            "Settings could not be saved"
        }
    }

    public var detail: String {
        switch failure {
        case .unreadable:
            "Your saved settings could not be read, so defaults are in use."
        case .readDenied:
            "Your saved settings could not be read, so defaults are in use. "
                + "Changes apply to this session only and the settings file is left untouched."
        case .unwritable:
            "Your last change applies to this session but will be lost when LightWeaver quits. "
                + "Check that the settings folder is writable and not locked "
                + "and that the disk has room."
        }
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(NativeTheme.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NativeTheme.text)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NativeTheme.warning.opacity(0.12),
            in: RoundedRectangle(cornerRadius: NativeTheme.groupRadius)
        )
        .overlay {
            RoundedRectangle(cornerRadius: NativeTheme.groupRadius)
                .strokeBorder(NativeTheme.warning.opacity(0.35), lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
        .lightWeaverIdentifier(.settingsPersistenceBanner)
    }
}
