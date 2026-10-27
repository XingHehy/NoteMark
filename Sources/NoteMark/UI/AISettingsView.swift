import SwiftUI

struct AISettingsView: View {
    @ObservedObject private var store = AIProviderStore.shared
    let language: AppLanguage
    let isActive: Bool

    @State private var draftProviders: [AIProviderConfiguration] = []
    @State private var apiKeys: [UUID: String] = [:]
    @State private var saved = false
    @State private var saveError: String?
    @State private var didLoad = false
    @State private var fetchedModels: [UUID: [String]] = [:]
    @State private var providerStatus: [UUID: String] = [:]
    @State private var busyProviders = Set<UUID>()
    @State private var testModelIDs: [UUID: UUID] = [:]
    @State private var providerFailures = Set<UUID>()
    @State private var expandedProviders = Set<UUID>()
    @State private var editingProviderID: UUID?
    @State private var keychainAccessNeeded = false
    @State private var keychainStatus: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("tab.ai"))
                        .font(.system(size: 25, weight: .bold))
                    Text(tr("ai.settings.help"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                modelDefaultsSection

                if keychainAccessNeeded {
                    HStack(spacing: 10) {
                        Image(systemName: "key.fill")
                            .foregroundStyle(.orange)
                        Text(keychainStatus ?? tr("ai.error.keychainPostponed"))
                            .font(.system(size: 12))
                        Spacer()
                        Button(tr("ai.keychainNotice.retry")) { loadDrafts() }
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.09),
                                in: RoundedRectangle(cornerRadius: 10))
                }

                HStack {
                    Text(tr("ai.provider.listTitle"))
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button {
                        discardEditing()
                        let provider = AIProviderConfiguration(
                            name: "", baseURL: "https://api.openai.com/v1",
                            models: [AIModelConfiguration(name: "", modelID: "")]
                        )
                        draftProviders.append(provider)
                        editingProviderID = provider.id
                        saved = false
                    } label: {
                        Label(tr("ai.provider.add"), systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(keychainAccessNeeded)
                }

                if draftProviders.isEmpty {
                    ContentUnavailableView(tr("ai.settings.empty"),
                                           systemImage: "sparkles",
                                           description: Text(tr("ai.settings.empty.help")))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 34)
                }

                if !draftProviders.isEmpty {
                    VStack(spacing: 0) {
                        ForEach($draftProviders) { $provider in
                            HStack(spacing: 12) {
                                Image(systemName: "line.3.horizontal")
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 22)
                                    .draggable(provider.id.uuidString)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(provider.name.isEmpty
                                         ? tr("ai.provider.unnamed") : provider.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                    Text("OpenAI Compatible · \(provider.models.count) \(tr("ai.models"))")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Text(tr(provider.isEnabled
                                        ? "ai.provider.enabled" : "ai.provider.disabled"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Toggle(tr("ai.provider.enabled"), isOn: Binding(
                                    get: { provider.isEnabled },
                                    set: { enabled in
                                        var updated = draftProviders
                                        if let index = updated.firstIndex(where: { $0.id == provider.id }) {
                                            updated[index].isEnabled = enabled
                                            persistList(updated)
                                        }
                                    }
                                ))
                                    .labelsHidden()
                                    .disabled(editingProviderID != nil)
                                Button(tr("ai.provider.edit")) {
                                    beginEditing(provider.id)
                                }
                                .buttonStyle(.bordered)
                                Button(role: .destructive) {
                                    persistList(draftProviders.filter { $0.id != provider.id })
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .help(tr("ai.provider.remove"))
                                .disabled(editingProviderID != nil)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                            .dropDestination(for: String.self) { values, _ in
                                guard editingProviderID == nil else { return false }
                                guard let first = values.first,
                                      let source = UUID(uuidString: first) else { return false }
                                moveProvider(source, before: provider.id)
                                return true
                            }
                            if provider.id != draftProviders.last?.id { Divider() }
                        }
                    }
                    .background(Color(nsColor: .controlBackgroundColor),
                                in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(Color.primary.opacity(0.08)))
                    .disabled(keychainAccessNeeded)
                }

                ForEach($draftProviders) { $provider in
                    if editingProviderID == provider.id {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            TextField(tr("ai.provider.name"), text: $provider.name)
                                .font(.system(size: 16, weight: .semibold))
                            Spacer()
                            Button(tr("ai.provider.cancel")) { discardEditing() }
                                .buttonStyle(.borderless)
                        }

                        Text(tr("ai.provider.apiSettings"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(tr("ai.provider.baseURL"))
                                .font(.system(size: 12, weight: .medium))
                            TextField("https://api.openai.com/v1", text: $provider.baseURL)
                                .textFieldStyle(.roundedBorder)
                                .textContentType(.URL)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(tr("ai.provider.apiKey"))
                                .font(.system(size: 12, weight: .medium))
                            SecureField(tr("ai.provider.apiKey.placeholder"), text: Binding(
                                get: { apiKeys[provider.id] ?? "" },
                                set: { apiKeys[provider.id] = $0; saved = false }
                            ))
                            .textFieldStyle(.roundedBorder)
                            Text(tr("ai.provider.keychain"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        Divider()
                        HStack {
                            Text(tr("ai.models"))
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Button(tr("ai.model.add")) {
                                provider.models.append(AIModelConfiguration(name: "", modelID: ""))
                                saved = false
                            }
                            .buttonStyle(.borderless)
                        }
                        ForEach($provider.models) { $item in
                            HStack(spacing: 8) {
                                TextField(tr("ai.model.name"), text: $item.name)
                                    .frame(maxWidth: .infinity)
                                TextField(tr("ai.model.id"), text: $item.modelID)
                                    .frame(maxWidth: .infinity)
                                Button(role: .destructive) {
                                    provider.models.removeAll { $0.id == item.id }
                                    saved = false
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                            }
                            .textFieldStyle(.roundedBorder)
                        }

                        if provider.models.filter({ !$0.modelID.isEmpty }).count > 1 {
                            Picker(tr("ai.provider.testModel"), selection: Binding(
                                get: {
                                    testModelIDs[provider.id] ??
                                    provider.models.first(where: { !$0.modelID.isEmpty })?.id ?? UUID()
                                },
                                set: { testModelIDs[provider.id] = $0 }
                            )) {
                                ForEach(provider.models.filter { !$0.modelID.isEmpty }) { model in
                                    Text(model.name.isEmpty ? model.modelID : model.name)
                                        .tag(model.id)
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            Button(tr("ai.provider.fetchModels")) {
                                fetchModels(for: provider)
                            }
                            Button(tr("ai.provider.testConnection")) {
                                testConnection(for: provider)
                            }
                            .disabled(!provider.models.contains(where: { !$0.modelID.isEmpty }))
                            if busyProviders.contains(provider.id) {
                                ProgressView().controlSize(.small)
                            }
                            if let status = providerStatus[provider.id] {
                                Text(status).font(.system(size: 11))
                                    .foregroundStyle(providerFailures.contains(provider.id) ? .red : .secondary)
                                    .lineLimit(2)
                            }
                        }
                        .disabled(busyProviders.contains(provider.id))

                        if let models = fetchedModels[provider.id], !models.isEmpty {
                            Text(tr("ai.provider.availableModels"))
                                .font(.system(size: 12, weight: .medium))
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 2) {
                                    ForEach(models, id: \.self) { modelID in
                                        Button {
                                            if !provider.models.contains(where: { $0.modelID == modelID }) {
                                                if let empty = provider.models.firstIndex(where: {
                                                    $0.name.isEmpty && $0.modelID.isEmpty
                                                }) {
                                                    provider.models[empty].name = modelID
                                                    provider.models[empty].modelID = modelID
                                                } else {
                                                    provider.models.append(AIModelConfiguration(
                                                        name: modelID, modelID: modelID
                                                    ))
                                                }
                                            }
                                        } label: {
                                            Label(modelID, systemImage: "plus.circle")
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.vertical, 3)
                                    }
                                }
                            }
                            .frame(height: 110)
                        }

                        DisclosureGroup(isExpanded: Binding(
                            get: { expandedProviders.contains(provider.id) },
                            set: { expanded in
                                if expanded { expandedProviders.insert(provider.id) }
                                else { expandedProviders.remove(provider.id) }
                            }
                        )) {
                        VStack(alignment: .leading, spacing: 8) {
                            Divider()
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(tr("ai.provider.systemPrompt"))
                                        .font(.system(size: 12, weight: .medium))
                                    Spacer()
                                    Button(tr("ai.provider.restorePrompt")) {
                                        provider.systemPrompt = AIProviderConfiguration.builtInSystemPrompt
                                    }
                                    .buttonStyle(.borderless)
                                }
                                TextEditor(text: $provider.systemPrompt)
                                    .font(.system(size: 12))
                                    .frame(height: 80)
                                    .overlay(RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(Color.primary.opacity(0.12)))
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text(tr("ai.provider.extraHeaders"))
                                    .font(.system(size: 12, weight: .medium))
                                TextEditor(text: $provider.extraHeadersJSON)
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(height: 64)
                                    .overlay(RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(Color.primary.opacity(0.12)))
                            }
                            Text(tr("ai.provider.overrides"))
                                .font(.system(size: 13, weight: .semibold))
                            Picker(tr("ai.proxy.strategy"), selection: $provider.proxyStrategy) {
                                Text(tr("ai.proxy.inherit")).tag(AIProxyStrategy.inherit)
                                Text(tr("ai.proxy.enabled")).tag(AIProxyStrategy.enabled)
                                Text(tr("ai.proxy.disabled")).tag(AIProxyStrategy.disabled)
                            }
                            .pickerStyle(.segmented)
                            if provider.proxyStrategy == .enabled {
                                TextField(tr("ai.proxy.independentURL"), text: $provider.proxyURL)
                                    .textFieldStyle(.roundedBorder)
                            }
                            HStack(spacing: 12) {
                                optionalNumberField(tr("ai.provider.timeout"), value: $provider.timeoutSeconds)
                                optionalNumberField(tr("ai.provider.retries"), value: $provider.retryCount)
                            }
                        }
                        .padding(.top, 12)
                        } label: {
                            Label(tr("section.advanced"), systemImage: "slider.horizontal.3")
                                .font(.system(size: 12, weight: .medium))
                        }
                        HStack {
                            Spacer()
                            if saved {
                                Label(tr("ai.settings.saved"), systemImage: "checkmark.circle")
                                    .foregroundStyle(.green)
                            }
                            Button(tr("ai.settings.save")) { saveEditedProvider() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor),
                                in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                    }
                }
                .disabled(keychainAccessNeeded)

            }
            .padding(24)
        }
        .onAppear {
            guard isActive, !didLoad else { return }
            didLoad = true
            loadDrafts()
        }
        .onChange(of: isActive) { _, active in
            guard active, !didLoad else { return }
            didLoad = true
            loadDrafts()
        }
        .onChange(of: draftProviders) { _, _ in saved = false }
        .alert(tr("ai.settings.saveError"), isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }

    private var modelDefaultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("ai.defaults.title"))
                .font(.system(size: 15, weight: .semibold))
            Text(tr("ai.defaults.help"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                modelRow(tr("ai.defaults.chat"), selection: Binding(
                    get: { store.defaultChoice?.id ?? "" },
                    set: { store.setDefaultChoiceID($0) }
                ), inherit: false)
                ForEach(AIQuickAction.allCases) { action in
                    Divider().padding(.leading, 16)
                    modelRow(tr("ai.defaults.\(action.rawValue)"), selection: Binding(
                        get: { store.quickChoiceID(for: action) },
                        set: { store.setQuickChoiceID($0, for: action) }
                    ), inherit: true)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13)
                .strokeBorder(Color.primary.opacity(0.08)))
        }
    }

    private func modelRow(_ title: String, selection: Binding<String>,
                          inherit: Bool) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 12)
            Picker(title, selection: selection) {
                if inherit { Text(tr("ai.defaults.inherit")).tag("") }
                ForEach(store.choices) { choice in
                    Text("\(choice.model.name) · \(choice.provider.name)")
                        .tag(choice.id)
                }
            }
            .labelsHidden()
            .frame(width: 270)
            .disabled(store.choices.isEmpty)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private func loadDrafts() {
        do {
            try store.ensureSecretsAvailable(language: language)
            draftProviders = store.providers
            apiKeys = Dictionary(uniqueKeysWithValues: store.providers.map {
                ($0.id, store.apiKey(for: $0.id))
            })
            keychainAccessNeeded = false
            keychainStatus = nil
        } catch {
            draftProviders = store.providers
            keychainAccessNeeded = true
            keychainStatus = AIErrorMessage.text(error, language: language)
        }
    }

    private func beginEditing(_ id: UUID) {
        discardEditing()
        editingProviderID = id
    }

    private func discardEditing() {
        guard editingProviderID != nil else { return }
        draftProviders = store.providers
        apiKeys = Dictionary(uniqueKeysWithValues: store.providers.map {
            ($0.id, store.apiKey(for: $0.id))
        })
        editingProviderID = nil
        saved = false
    }

    private func saveEditedProvider() {
        do {
            try store.replaceProviders(with: draftProviders, apiKeys: apiKeys,
                                       globalNetwork: store.globalNetwork)
            saved = true
            saveError = nil
        } catch {
            saved = false
            saveError = AIErrorMessage.text(error, language: language)
        }
    }

    private func persistList(_ updated: [AIProviderConfiguration]) {
        do {
            try store.replaceProviders(with: updated, apiKeys: apiKeys,
                                       globalNetwork: store.globalNetwork)
            draftProviders = store.providers
            apiKeys = Dictionary(uniqueKeysWithValues: store.providers.map {
                ($0.id, store.apiKey(for: $0.id))
            })
            saveError = nil
        } catch {
            draftProviders = store.providers
            saveError = AIErrorMessage.text(error, language: language)
        }
    }

    private func moveProvider(_ source: UUID, before target: UUID) {
        guard source != target, let from = draftProviders.firstIndex(where: { $0.id == source }) else {
            return
        }
        var updated = draftProviders
        let moved = updated.remove(at: from)
        guard let destination = updated.firstIndex(where: { $0.id == target }) else {
            return
        }
        updated.insert(moved, at: destination)
        persistList(updated)
    }

    private func optionalNumberField(_ title: String, value: Binding<Int?>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            TextField(tr("ai.provider.inheritValue"), text: Binding(
                get: { value.wrappedValue.map(String.init) ?? "" },
                set: { value.wrappedValue = $0.isEmpty ? nil : Int($0) }
            ))
            .textFieldStyle(.roundedBorder)
        }
    }

    private func fetchModels(for provider: AIProviderConfiguration) {
        let id = provider.id
        busyProviders.insert(id)
        providerStatus[id] = nil
        providerFailures.remove(id)
        let key = apiKeys[id] ?? ""
        let global = store.globalNetwork
        Task {
            defer { busyProviders.remove(id) }
            do {
                let models = try await OpenAICompatibleClient().listModels(
                    provider: provider, apiKey: key, global: global
                )
                fetchedModels[id] = models
                providerStatus[id] = String(format: tr("ai.provider.modelCount"), models.count)
            } catch {
                providerFailures.insert(id)
                providerStatus[id] = AIErrorMessage.text(error, language: language)
            }
        }
    }

    private func testConnection(for provider: AIProviderConfiguration) {
        let selectedID = testModelIDs[provider.id]
        guard let model = provider.models.first(where: {
            $0.id == selectedID && !$0.modelID.isEmpty
        }) ?? provider.models.first(where: { !$0.modelID.isEmpty }) else { return }
        let id = provider.id
        busyProviders.insert(id)
        providerStatus[id] = nil
        providerFailures.remove(id)
        let key = apiKeys[id] ?? ""
        let global = store.globalNetwork
        Task {
            defer { busyProviders.remove(id) }
            do {
                try await OpenAICompatibleClient().testConnection(
                    choice: AIModelChoice(provider: provider, model: model),
                    apiKey: key, global: global
                )
                providerStatus[id] = tr("ai.provider.testSuccess")
            } catch {
                providerFailures.insert(id)
                providerStatus[id] = AIErrorMessage.text(error, language: language)
            }
        }
    }
}
