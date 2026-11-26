import SwiftUI

@MainActor
struct SignInCompletionBanner: View {
    let manager: SignInManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let toast = manager.completionToast {
                HStack(spacing: 8) {
                    Image(systemName: toast.succeeded ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(toast.succeeded ? Color.green : Color.orange)
                    Text(toast.message)
                        .font(.footnote.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        manager.dismissCompletionToast(id: toast.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭签到结果")
                }
                .foregroundStyle(.primary)
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .padding(.vertical, 8)
                .glassSurface(in: RoundedRectangle(cornerRadius: 16))
                .frame(maxWidth: 480)
                .accessibilityIdentifier("sign.completionToast")
                .transition(.opacity.combined(with: reduceMotion ? .identity : .move(edge: .top)))
                .task(id: toast.id) {
                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                    manager.dismissCompletionToast(id: toast.id)
                }
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.2), value: manager.completionToast?.id)
    }
}
