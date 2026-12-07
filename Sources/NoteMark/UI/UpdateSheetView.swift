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
                if let notes = release.body, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ScrollView {
                        MarkdownMessageView(source: notes)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 215)
                    .background(Color(nsColor: .controlBackgroundColor),
                                in: RoundedRectangle(cornerRadius: 12))
                } else {
                    Text(tr("update.releaseNotesUnavailable"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                switch updates.installState {
                case .idle:
                    Text(tr("update.installHelp"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                case .downloading(let progress):
                    VStack(alignment: .leading, spacing: 6) {
                        if let progress {
                            ProgressView(value: progress)
                            Text(String(format: tr("update.downloadingPercent"), Int((progress * 100).rounded())))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                            Text(tr("update.downloading"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                case .verifying:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(tr("update.verifying"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                case .installing:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(tr("update.installing"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                case .failed(let message):
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                }

                HStack {
                    if !updates.installState.isBusy, release.downloadURL != nil {
                        Button(tr("update.openRelease")) {
                            NSWorkspace.shared.open(release.htmlURL)
                        }
                    }
                    Spacer()
                    if updates.installState.isBusy {
                        Button(tr("update.cancel")) {
                            updates.cancelUpdate()
                        }
                        .disabled({
                            if case .downloading = updates.installState { return false }
                            return true
                        }())
                    } else {
                        Button(tr("update.later")) { dismiss() }
                        if release.downloadURL != nil {
                            Button(tr("update.download")) {
                                updates.startUpdate(for: release)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button(tr("update.openRelease")) {
                                NSWorkspace.shared.open(release.htmlURL)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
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
