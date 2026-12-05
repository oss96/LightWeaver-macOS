import SwiftUI

/// The toasts at the bottom centre of the window, newest at the bottom, stacking upward.
struct ToastStack: View {
    let center: ToastCenter

    var body: some View {
        VStack(spacing: NativeTheme.toastGap) {
            ForEach(center.toasts) { toast in
                ToastCapsule(toast: toast, center: center)
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
        .padding(.horizontal, NativeTheme.toastBottomInset)
        .padding(.bottom, NativeTheme.toastBottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(NativeTheme.toastAnimation, value: center.toasts.map(\.id))
        .accessibilityElement(children: .contain)
        .lightWeaverIdentifier(.toastStack)
    }
}

/// One glass capsule: icon, message, an optional action and a close button.
private struct ToastCapsule: View {
    let toast: Toast
    let center: ToastCenter

    var body: some View {
        CappedWidthLayout(maximum: NativeTheme.toastMaximumWidth) { content }
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: NativeTheme.toastRadius))
            .onHover { center.setHovering($0, over: toast.id) }
            .accessibilityElement(children: .contain)
    }

    private var content: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(tint)
                .frame(width: 19)
                .accessibilityHidden(true)
            Text(toast.message)
                .foregroundStyle(NativeTheme.text)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let action = toast.action {
                Button(action.title) { center.performAction(toast.id) }
                    .glassButtonStyle()
                    .fontWeight(.semibold)
                    .lightWeaverIdentifier(.toastAction)
            }
            Button {
                center.close(toast.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
            }
            .glassCircleButtonStyle()
            .accessibilityLabel("Close")
            .lightWeaverIdentifier(.toastClose)
        }
        .font(.system(size: 13))
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .frame(minHeight: NativeTheme.toastHeight)
    }

    private var symbol: String {
        switch toast.kind {
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .error: "exclamationmark.circle.fill"
        }
    }

    private var tint: Color {
        switch toast.kind {
        case .info: NativeTheme.accentForeground
        case .success: NativeTheme.toastSuccess
        case .error: NativeTheme.toastError
        }
    }
}
