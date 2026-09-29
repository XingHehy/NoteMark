import AppKit
import SwiftUI

struct UpdateSheetView: View {
    @ObservedObject var updates: UpdateService
    let language: AppLanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("update.title"))
                        .font(.system(size: 22, weight: .bold))
                    if let release = updates.availableRelease {
                        Text(String(format: tr("update.versionPair"),
                                    updates.currentVersion, release.version))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            if let release = updates.availableRelease {
                Text(tr("update.releaseNotes"))
                    .font(.system(size: 13, weight: .semibold))
                ScrollView {
                    MarkdownMessageView(source: release.body ?? "")
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 215)
                .background(Color(nsColor: .controlBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 12))

                Text(tr("update.installHelp"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                HStack {
                    Spacer()
                    Button(tr("update.later")) { dismiss() }
                    Button(tr(release.downloadURL == nil ? "update.openRelease" : "update.download")) {
                        NSWorkspace.shared.open(release.downloadURL ?? release.htmlURL)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                Text(tr("update.upToDate"))
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button(tr("update.later")) { dismiss() }
                }
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func tr(_ key: String) -> String {
        L10n.tr(key, language: language)
    }
}
