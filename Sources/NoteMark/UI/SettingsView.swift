import AppKit
import SwiftUI

enum AppSettingsTab: CaseIterable, Hashable {
    case general, markdown, selection, ai, advanced, about

    var titleKey: String {
        switch self {
        case .general: "tab.general"
        case .markdown: "tab.markdown"
        case .selection: "selection.title"
        case .ai: "tab.ai"
        case .advanced: "tab.advanced"
        case .about: "tab.about"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .markdown: "number"
        case .selection: "cursorarrow.and.square.on.square.dashed"
        case .ai: "sparkles"
        case .advanced: "slider.horizontal.3"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var updates = UpdateService.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var tabAccent: Color {
        colorScheme == .dark
            ? Color(red: 0.90, green: 0.68, blue: 0.28)
            : Color(red: 0.66, green: 0.43, blue: 0.08)
    }

    private var paragraphTriggers: [MarkdownTrigger] {
        MarkdownTrigger.all.filter { $0.command != .divider }
    }

    private var dividerTriggers: [MarkdownTrigger] {
        MarkdownTrigger.all.filter { $0.command == .divider }
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            ZStack {
                tabPage(.general) { generalTab }
                tabPage(.markdown) { markdownTab }
                tabPage(.selection) { SelectionPaletteSettingsView(language: model.language) }
                tabPage(.ai) {
                    AISettingsView(language: model.language, isActive: model.settingsTab == .ai)
                }
                tabPage(.advanced) { advancedTab }
                tabPage(.about) { aboutTab }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 640, minHeight: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $model.showUpdateSheet) {
            UpdateSheetView(updates: updates, language: model.language)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 5) {
            ForEach(AppSettingsTab.allCases, id: \.self) { tab in
                let selected = model.settingsTab == tab
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                        model.settingsTab = tab
                    }
                } label: {
                    Label(tr(tab.titleKey), systemImage: tab.symbol)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? tabAccent : Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 9)
                                    .fill(tabAccent.opacity(0.13))
                                    .overlay(RoundedRectangle(cornerRadius: 9)
                                        .strokeBorder(tabAccent.opacity(0.17)))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(5)
        .background(Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13)
            .strokeBorder(Color.primary.opacity(0.07)))
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 18)
    }

    private func tabPage<Content: View>(
        _ tab: AppSettingsTab,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let selected = model.settingsTab == tab
        return content()
            .opacity(selected ? 1 : 0)
            .allowsHitTesting(selected)
            .accessibilityHidden(!selected)
    }

    private var generalTab: some View {
        settingsScroll {
            pageHeader(tr("section.general"), subtitle: tr("general.subtitle"))

            card {
                HStack(spacing: 16) {
                    Image(systemName: "number.square.fill")
                        .font(.system(size: 32, weight: .regular))
                        .foregroundStyle(Color(red: 0.82, green: 0.59, blue: 0.16))
                        .frame(width: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("general.enable"))
                            .font(.system(size: 15, weight: .semibold))
                        Text(tr("general.enable.help"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    Toggle(tr("general.enable"), isOn: Binding(
                        get: { model.markdownEnabled },
                        set: { _ in model.toggleMarkdown() }
                    ))
                    .labelsHidden()
                }
                .padding(18)
            }

            sectionHeading(tr("section.startup"), icon: "power")
            card {
                settingRow(tr("general.login"), subtitle: tr("general.login.help")) {
                    Toggle(tr("general.login"), isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    ))
                    .labelsHidden()
                }
                rowDivider
                settingRow(tr("general.silent"), subtitle: tr("general.silent.help")) {
                    Toggle(tr("general.silent"), isOn: Binding(
                        get: { model.silentLaunch },
                        set: { model.setSilentLaunch($0) }
                    ))
                    .labelsHidden()
                }
            }
            if model.loginItemNeedsApproval {
                notice(tr("general.login.approval"), color: .orange)
            }
            if let error = model.loginItemError {
                notice(error, color: .red)
            }

            sectionHeading(tr("general.theme"), icon: "circle.lefthalf.filled")
            card {
                settingRow(tr("general.theme")) {
                    Picker(tr("general.theme"), selection: Binding(
                        get: { model.theme },
                        set: { model.setTheme($0) }
                    )) {
                        Text(tr("theme.light")).tag(AppTheme.light)
                        Text(tr("theme.dark")).tag(AppTheme.dark)
                        Text(tr("theme.auto")).tag(AppTheme.auto)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                }
            }

            sectionHeading(tr("general.language"), icon: "globe")
            card {
                settingRow(tr("general.language")) {
                    Picker(tr("general.language"), selection: Binding(
                        get: { model.language },
                        set: { model.setLanguage($0) }
                    )) {
                        Text(tr("language.system")).tag(AppLanguage.system)
                        Text("English").tag(AppLanguage.english)
                        Text("简体中文").tag(AppLanguage.simplifiedChinese)
                    }
                    .labelsHidden()
                    .frame(width: 165)
                }
            }

            sectionHeading(tr("section.accessibility"), icon: "hand.raised")
            card {
                let accessHealthy = model.permissionGranted && !model.accessibilityAccessDenied
                let statusKey = accessHealthy ? "access.connected"
                    : (model.accessibilityAccessDenied ? "access.rejected" : "access.required")
                let helpKey = accessHealthy ? "access.connected.help"
                    : (model.accessibilityAccessDenied
                        ? (model.appBundleMissing ? "access.bundleMoved.help" : "access.rejected.help")
                        : "access.help")
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: accessHealthy ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 23))
                        .foregroundStyle(accessHealthy ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr(statusKey))
                            .font(.system(size: 14, weight: .semibold))
                        Text(tr(helpKey))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        if !accessHealthy {
                            Button(tr("access.open")) { model.requestPermission() }
                                .controlSize(.small)
                                .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)

                rowDivider

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("access.notesDb.title"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(tr("access.notesDb.benefits"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        Toggle(tr("access.notesDb.title"), isOn: Binding(
                            get: { model.useNotesDatabase },
                            set: { model.setUseNotesDatabase($0) }
                        ))
                        .labelsHidden()
                    }
                    if model.useNotesDatabase {
                        HStack(spacing: 8) {
                            Image(systemName: model.notesDatabaseAccessGranted
                                  ? "checkmark.circle.fill"
                                  : "exclamationmark.triangle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(model.notesDatabaseAccessGranted ? Color.green : Color.orange)
                            Text(tr(model.notesDatabaseAccessGranted
                                    ? "access.notesDb.connected"
                                    : "access.notesDb.permissionRequired"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if !model.notesDatabaseAccessGranted {
                                Button(tr("access.notesDb.openSettings")) {
                                    model.openFullDiskAccessSettings()
                                }
                                .controlSize(.small)
                                Button {
                                    model.refreshNotesDatabaseAccess()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .controlSize(.small)
                                .help(tr("quickOpen.refresh"))
                                .accessibilityLabel(tr("quickOpen.refresh"))
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(18)
            }
            .onAppear { model.refreshNotesDatabaseAccess() }

            sectionHeading(tr("section.notesCommands"), icon: "command")
            card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(tr("quickOpen.title"))
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text("⌘⇧O")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    rowDivider
                    Text(tr("slash.help"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text("/ask     /search     /outline     /ai")
                        .font(.system(size: 12, design: .monospaced))
                }
                .padding(18)
            }
        }
    }

    private var markdownTab: some View {
        settingsScroll {
            pageHeader(tr("section.markdown"), subtitle: tr("markdown.help"))
            sectionHeading(tr("section.block"), icon: "text.alignleft")
            card {
                ForEach(paragraphTriggers.indices, id: \.self) { index in
                    let trigger = paragraphTriggers[index]
                    if index > 0 { rowDivider }
                    HStack(spacing: 14) {
                        Text(String(trigger.literal.dropLast()))
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                            .frame(width: 56, height: 30)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                        Text(tr("format.\(trigger.command.rawValue)"))
                            .font(.system(size: 13))
                        Spacer()
                        Toggle(tr("format.\(trigger.command.rawValue)"), isOn: Binding(
                            get: { model.isEnabled(trigger) },
                            set: { model.setEnabled(trigger, enabled: $0) }
                        ))
                        .labelsHidden()
                        .disabled(!model.markdownEnabled)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                }
            }

            sectionHeading(tr("section.structure"), icon: "line.3.horizontal")
            Text(tr("divider.help"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            card {
                ForEach(dividerTriggers.indices, id: \.self) { index in
                    let trigger = dividerTriggers[index]
                    if index > 0 { rowDivider }
                    HStack(spacing: 14) {
                        Text(String(trigger.literal.dropLast()))
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .frame(width: 56, height: 30)
                            .background(Color.primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 6))
                        Text(tr("format.divider"))
                            .font(.system(size: 13))
                        Spacer()
                        Toggle(tr("format.divider"), isOn: Binding(
                            get: { model.isEnabled(trigger) },
                            set: { model.setEnabled(trigger, enabled: $0) }
                        ))
                        .labelsHidden()
                        .disabled(!model.markdownEnabled)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                }
            }

            sectionHeading(tr("section.inline"), icon: "textformat")
            Text(tr("inline.help"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            card {
                ForEach(InlineStyle.allCases.indices, id: \.self) { index in
                    let style = InlineStyle.allCases[index]
                    if index > 0 { rowDivider }
                    HStack(spacing: 14) {
                        Text(style.example)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(.primary)
                            .frame(width: 130, height: 30)
                            .background(Color.primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 6))
                        Text(tr("inline.\(style.rawValue)"))
                            .font(.system(size: 13))
                        Spacer()
                        Toggle(tr("inline.\(style.rawValue)"), isOn: Binding(
                            get: { model.isEnabled(style) },
                            set: { model.setEnabled(style, enabled: $0) }
                        ))
                        .labelsHidden()
                        .disabled(!model.markdownEnabled)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                }
            }
        }
    }

    private var advancedTab: some View {
        settingsScroll {
            pageHeader(tr("section.advanced"), subtitle: tr("advanced.subtitle"))
            AIGlobalNetworkSettingsView(language: model.language)
            card {
                settingRow(tr("advanced.debug"), subtitle: tr("advanced.debug.help")) {
                    Toggle(tr("advanced.debug"), isOn: Binding(
                        get: { model.debugEnabled },
                        set: { _ in model.toggleDebug() }
                    ))
                    .labelsHidden()
                }
            }

            if model.debugEnabled {
                sectionHeading(tr("debug.lastAction"), icon: "waveform.path.ecg")
                card {
                    Text(model.lastAction)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                }

                if let context = model.context ?? model.lastContext {
                    sectionHeading(tr(model.context == nil ? "debug.lastSnapshot" : "debug.currentEditor"),
                                   icon: "text.alignleft")
                    card {
                        VStack(alignment: .leading, spacing: 12) {
                            debugLine(tr("debug.selection"),
                                      "{\(context.selectedRange.location), \(context.selectedRange.length)}")
                            debugLine(tr("debug.selectedText"), context.selectedText.debugDescription)
                            debugLine(tr("debug.caretRect"),
                                      context.selectionRect.map(String.init(describing:)) ?? tr("debug.unavailable"))
                            debugLine(tr("debug.currentLine"), context.currentLine.debugDescription)
                            Divider()
                            Text(context.value)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(Color.primary.opacity(0.05),
                                            in: RoundedRectangle(cornerRadius: 8))
                        }
                        .padding(18)
                    }
                } else {
                    Text(tr("debug.empty"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var aboutTab: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 88, height: 88)
                .padding(.bottom, 8)
            Text("NoteMark")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text(updates.currentBuild.isEmpty
                ? String(format: tr("about.version"), updates.currentVersion)
                : String(format: tr("about.versionWithBuild"), updates.currentVersion, updates.currentBuild))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text(tr("about.description"))
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .padding(.top, 10)
            Text(tr("about.local"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button {
                        Task { await updates.checkForUpdates() }
                    } label: {
                        if updates.isChecking {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(tr("update.check"), systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(updates.isChecking)
                    if let release = updates.availableRelease {
                        Button {
                            model.showUpdatePage()
                        } label: {
                            Label(String(format: tr("update.available"), release.version),
                                  systemImage: "arrow.down.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                if updates.hasChecked && !updates.isChecking {
                    Text(updateCheckStatusText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
            Link(destination: URL(string: "https://github.com/XingHehy/NoteMark")!) {
                HStack(spacing: 8) {
                    githubMark
                    Text("XingHehy/NoteMark")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Color(nsColor: .controlBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .font(.system(size: 12, weight: .medium))
            .buttonStyle(.plain)
            .padding(.top, 20)
            .frame(maxWidth: 530)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .padding(32)
    }

    private var updateCheckStatusText: String {
        switch updates.lastCheckError {
        case .network:
            return tr("update.checkFailed.network")
        case .failed:
            return tr("update.checkFailed")
        case nil:
            return tr(updates.availableRelease == nil ? "update.upToDate" : "update.ready")
        }
    }

    private var githubMark: some View {
        Group {
            if let url = Bundle.main.url(forResource: "github-mark", withExtension: "svg"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image)
                    .resizable()
                    .renderingMode(.template)
            } else {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .resizable()
            }
        }
        .frame(width: 14, height: 14)
    }

    private var rowDivider: some View {
        Divider().padding(.leading, 18)
    }

    private func tr(_ key: String) -> String {
        L10n.tr(key, language: model.language)
    }

    private func pageHeader(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 25, weight: .bold))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 2)
    }

    private func sectionHeading(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 3)
    }

    private func settingRow<Control: View>(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 16)
            control()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func notice(_ message: String, color: Color) -> some View {
        Label(message, systemImage: "info.circle")
            .font(.system(size: 12))
            .foregroundStyle(color)
    }

    private func debugLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 115, alignment: .leading)
            Text(value)
                .textSelection(.enabled)
        }
        .font(.system(size: 12, design: .monospaced))
    }

    private func settingsScroll<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, 28)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
