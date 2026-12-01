import SwiftUI

struct UpdateAvailableSheet: View {
    let release: AboutRelease
    let currentVersion: String
    let currentBuild: Int
    let onOpenAbout: () -> Void
    let onIgnore: () -> Void
    let onLater: () -> Void

    @State private var measuredHeight: CGFloat = 360
    @State private var isShowingFullReleaseNotes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            updateSummary
            actions
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: UpdateSheetHeightKey.self, value: proxy.size.height)
            }
        }
        .onPreferenceChange(UpdateSheetHeightKey.self, perform: updateMeasuredHeight)
        .modifier(UpdateSheetGeometryHeight(measuredHeight: $measuredHeight))
        .presentationDetents([.height(measuredHeight), .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $isShowingFullReleaseNotes) {
            if let notes = release.fullReleaseNotes {
                ReleaseNotesReaderSheet(version: release.displayVersion, markdown: notes)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 12) {
            Image("TiebaArcAboutIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 7) {
                Text("发现新版本")
                    .font(.headline)
                FloatingControlGroup(spacing: 7) {
                    HStack(spacing: 7) {
                        versionCapsule(currentVersionLabel)
                        Image(systemName: "arrow.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        versionCapsule(release.displayVersion)
                    }
                }
            }
            .padding(.bottom, 1)
            Spacer(minLength: 0)
        }
    }

    private var updateSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("本次更新", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(release.displaySummary)
                .font(.body)
                .foregroundStyle(.primary)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if release.fullReleaseNotes != nil {
                Button {
                    isShowingFullReleaseNotes = true
                } label: {
                    Label("查看完整更新日志", systemImage: "doc.text")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityIdentifier("update.fullReleaseNotes")
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button(action: onOpenAbout) {
                Label("前往更新", systemImage: "arrow.down.circle")
                    .frame(maxWidth: .infinity)
            }
            .floatingButtonStyle(prominent: true)

            FloatingControlGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button(action: onLater) {
                        Text("稍后")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .contentShape(Capsule())
                    }
                    .floatingButtonStyle()
                    Button(action: onIgnore) {
                        Text("忽略此版本")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .contentShape(Capsule())
                    }
                    .floatingButtonStyle()
                }
            }
        }
    }

    private func versionCapsule(_ version: String) -> some View {
        Text(version)
            .font(.caption.monospacedDigit().weight(.medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .glassSurface(in: Capsule())
    }

    private var currentVersionLabel: String {
        let version = AboutVersion(currentVersion).rawValue
        return currentBuild > 0 ? "\(version) (\(currentBuild))" : version
    }

    private func updateMeasuredHeight(_ height: CGFloat) {
        let resolved = max(height, 1)
        if abs(resolved - measuredHeight) > 1 {
            measuredHeight = resolved
        }
    }
}

private struct ReleaseNotesReaderSheet: View {
    @Environment(\.dismiss) private var dismiss

    let version: String
    let markdown: String

    private var formattedNotes: AttributedString {
        (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(formattedNotes)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
            }
            .navigationTitle("\(version) 更新日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct UpdateSheetGeometryHeight: ViewModifier {
    @Binding var measuredHeight: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { height in
                let resolved = max(height, 1)
                if abs(resolved - measuredHeight) > 1 {
                    measuredHeight = resolved
                }
            }
        } else {
            content
        }
    }
}

private struct UpdateSheetHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
