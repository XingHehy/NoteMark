import SwiftUI

struct AIGlobalNetworkSettingsView: View {
    @ObservedObject private var store = AIProviderStore.shared
    let language: AppLanguage
    @State private var draft = AIGlobalNetworkSettings()
    @State private var didLoad = false
    @State private var errorMessage: String?
    @State private var saved = false
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "network")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("ai.global.title"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                        Text(tr("ai.global.subtitle"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("ai.global.title"))

            if isExpanded {
                Divider().padding(.leading, 18)
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(tr("ai.global.proxyEnabled"), isOn: $draft.proxyEnabled)
                    TextField(tr("ai.global.proxyURL"), text: $draft.proxyURL)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!draft.proxyEnabled)
                    Text(tr("ai.proxy.fallback"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        numberField(tr("ai.global.timeout"), value: $draft.timeoutSeconds)
                        numberField(tr("ai.global.retries"), value: $draft.retryCount)
                    }
                    HStack {
                        Spacer()
                        if saved {
                            Label(tr("ai.settings.saved"), systemImage: "checkmark.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.green)
                        }
                        Button(tr("ai.settings.save")) {
                            do {
                                try store.updateGlobalNetwork(draft)
                                saved = true
                                errorMessage = nil
                            } catch {
                                saved = false
                                errorMessage = AIErrorMessage.text(error, language: language)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(18)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13)
            .strokeBorder(Color.primary.opacity(0.08)))
        .onAppear {
            guard !didLoad else { return }
            draft = store.globalNetwork
            didLoad = true
        }
        .onChange(of: draft) { _, _ in saved = false }
        .alert(tr("ai.settings.saveError"), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func numberField(_ title: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            TextField(title, value: value, format: .number)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }
}
