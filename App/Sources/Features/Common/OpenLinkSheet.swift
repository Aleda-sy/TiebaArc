import SwiftUI
import SafariServices

struct ExternalSafariSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct OpenLinkSheet: View {
    let onOpen: (AppRoute) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error = false

    var body: some View {
        NavigationStack {
            Form {
                Section("贴吧链接、分享文本或帖号") {
                    TextField("https://tieba.baidu.com/p/…", text: $text, axis: .vertical)
                        .lineLimit(3...6)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("link.input")
                    PasteButton(payloadType: String.self) { values in
                        text = values.joined(separator: "\n")
                        open()
                    }
                }
                if error {
                    Text("未识别到有效贴吧链接或帖号").foregroundStyle(.red)
                }
            }
            .navigationTitle("打开贴吧链接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") { dismiss() }.tint(.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("打开", systemImage: "arrow.up.right") { open() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("link.open")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func open() {
        guard let destination = TiebaLinkParser.parse(text) else { error = true; return }
        dismiss()
        onOpen(destination.route)
    }
}
