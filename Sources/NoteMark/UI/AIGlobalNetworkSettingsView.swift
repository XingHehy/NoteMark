import SwiftUI

struct AIGlobalNetworkSettingsView: View {
    @ObservedObject private var store = AIProviderStore.shared
    let language: AppLanguage
    @State private var draft = AIGlobalNetworkSettings()
    @State private var didLoad = false
    @State private var errorMessage: String?
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(tr("ai.global.title"), systemImage: "network")
                .font(.system(size: 14, weight: .semibold))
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
