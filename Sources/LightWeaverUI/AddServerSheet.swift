import LightWeaverCore
import SwiftUI

public struct AddServerSheet: View {
    @Bindable private var model: ServerProfileModel
    private let onDismiss: () -> Void

    public init(model: ServerProfileModel, onDismiss: @escaping () -> Void) {
        self.model = model
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NativeTheme.signInSectionGap) {
            header

            GlassSegmentedPicker(
                title: "Authentication Mode",
                selection: $model.addServerAuthMode,
                segments: Self.modeOrder.map { GlassSegment(value: $0, title: $0.rawValue) }
            )
            .lightWeaverIdentifier(.addServerModeSegmented)

            switch model.addServerAuthMode {
            case .password:
                passwordForm
            case .quickConnect:
                quickConnectForm
            }
        }
        .frame(width: NativeTheme.signInContentWidth)
        .padding(NativeTheme.signInPadding)
        .background(NativeTheme.window)
        .tint(NativeTheme.controlTint)
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.addServerSheet)
        #if DEBUG
        .accessibilityValue(model.verificationAccountReadinessStatus.description)
        #endif
        .onAppear {
            #if DEBUG
            model.prepareVerificationTestAccount()
            #endif
        }
    }

    /// Quick Connect leads the switch, as in the design; Password stays the default mode.
    static let modeOrder: [AddServerAuthMode] = [.quickConnect, .password]

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("LightWeaver")
                .font(.system(size: 13, weight: .semibold))
                .tracking(0.26)
                .foregroundStyle(NativeTheme.accentForeground)
            Text("Sign in")
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.26)
                .foregroundStyle(NativeTheme.text)
            Text("Enter your Jellyfin server’s address, then sign in.")
                .font(.system(size: 13))
                .foregroundStyle(NativeTheme.text2)
        }
    }

    private var errorField: AddServerErrorField? {
        model.addServerError.map { AddServerErrorField(message: $0, in: model.addServerAuthMode) }
    }

    private func error(for field: AddServerErrorField) -> String? {
        errorField == field ? model.addServerError : nil
    }

    private var passwordForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isDedicatedTestAccountReady {
                Text(model.addServerURL)
                    .font(.system(size: 13))
                    .foregroundStyle(NativeTheme.text)
                Text("Dedicated test account ready")
                    .font(.system(size: 12))
                    .foregroundStyle(NativeTheme.text2)
                    #if DEBUG
                    .lightWeaverIdentifier(.addServerTestAccountReady)
                    #endif
                if let message = error(for: .serverURL) {
                    SignInErrorText(message: message)
                }
            } else {
                serverField
                SignInField(
                    label: "Username",
                    text: $model.addServerUsername,
                    prompt: "Username",
                    error: error(for: .username),
                    identifier: .addServerUsernameField
                )
                SignInField(
                    label: "Password",
                    text: $model.addServerPassword,
                    prompt: "Password",
                    kind: .secure,
                    error: error(for: .password),
                    identifier: .addServerPasswordField,
                    onSubmit: submitPassword
                )
            }

            generalError

            actions(
                primaryTitle: model.isAuthenticating ? "Signing in…" : "Sign In",
                primaryIdentifier: .addServerSubmitButton,
                primaryAction: submitPassword
            )
        }
    }

    private var quickConnectForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            serverField

            if let code = model.quickConnectCode {
                QuickConnectCodeView(code: code)
                generalError
                HStack(spacing: 10) {
                    Spacer()
                    Button("Cancel Quick Connect") {
                        model.cancelQuickConnect()
                    }
                    .glassButtonStyle()
                    cancelButton
                }
            } else {
                generalError
                actions(
                    primaryTitle: model.isAuthenticating ? "Requesting…" : "Get Code",
                    primaryIdentifier: .addServerQuickConnectButton
                ) {
                    Task { await model.initiateQuickConnect() }
                }
            }
        }
    }

    private var serverField: some View {
        SignInField(
            label: "Server address",
            text: $model.addServerURL,
            prompt: "http://media.lan:8096",
            error: error(for: .serverURL),
            identifier: .addServerURLField
        )
    }

    @ViewBuilder
    private var generalError: some View {
        if let message = error(for: .general) {
            SignInErrorText(message: message)
        }
    }

    private func actions(
        primaryTitle: String,
        primaryIdentifier: AccessibilityIdentifier,
        primaryAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Spacer()

            cancelButton

            Button(action: primaryAction) {
                SignInButtonLabel(title: primaryTitle)
            }
            .glassButtonStyle(prominent: true)
            .disabled(model.isAuthenticating)
            .lightWeaverIdentifier(primaryIdentifier)
        }
        .padding(.top, 6)
    }

    private var cancelButton: some View {
        Button(action: dismiss) {
            SignInButtonLabel(title: "Cancel", isPrimary: false)
        }
        .glassButtonStyle()
        .keyboardShortcut(.cancelAction)
        .lightWeaverIdentifier(.addServerCancelButton)
    }

    private var isDedicatedTestAccountReady: Bool {
        #if DEBUG
        model.verificationTestAccountReady
        #else
        false
        #endif
    }

    private func dismiss() {
        model.resetAddServerForm()
        onDismiss()
    }

    private func submitPassword() {
        Task {
            if await model.submitPasswordLogin() {
                onDismiss()
            }
        }
    }
}
