import AppKit
import SwiftUI

struct NotesQuickOpenView: View {
    @ObservedObject private var library = NotesLibraryModel.shared
    let language: AppLanguage
    let open: (NotesSearchItem) -> Void
    let close: () -> Void

    @State private var query = ""
    @State private var selectedID: String?
    @State private var keyMonitor: Any?
    @FocusState private var searchFocused: Bool

    private var results: [NotesSearchItem] { library.matches(query) }
    private var selected: NotesSearchItem? {
        results.first { $0.id == selectedID } ?? results.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(tr("quickOpen.placeholder"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 19))
                    .focused($searchFocused)
                    .onSubmit {
                        if let selected { open(selected) }
                    }
                if library.isLoading { ProgressView().controlSize(.small) }
                Button {
                    library.load(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help(tr("quickOpen.refresh"))
                .accessibilityLabel(tr("quickOpen.refresh"))
            }
            .padding(21)
            Divider()
            if let error = library.errorMessage {
                VStack(spacing: 13) {
                    ContentUnavailableView(tr("quickOpen.error"),
                                           systemImage: "exclamationmark.triangle",
                                           description: Text(error))
                    Text(tr("quickOpen.permissionHelp"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Button(tr("quickOpen.openAutomation")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            } else {
                HStack(spacing: 0) {
                    ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(results) { item in
                                Button {
                                    selectedID = item.id
                                } label: {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "note.text")
                                            .foregroundStyle(.secondary)
                                            .padding(.top, 2)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 5) {
                                                if item.isPinned {
                                                    Image(systemName: "pin.fill")
                                                        .font(.system(size: 9))
                                                        .foregroundStyle(Color.orange.opacity(0.85))
                                                }
                                                Text(item.title)
                                                    .font(.system(size: 13, weight: .medium))
                                                    .lineLimit(1)
                                                Spacer(minLength: 4)
                                                if let shortDate = item.shortModifiedDate {
                                                    Text(shortDate)
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(.tertiary)
                                                }
                                            }
                                            let subtitle = item.previewSnippet.isEmpty ? item.folder : item.previewSnippet
                                            if !subtitle.isEmpty {
                                                Text(subtitle)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(item.id == selected?.id
                                                ? Color.accentColor.opacity(0.10) : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 9))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .onTapGesture(count: 2) { open(item) }
                                .id(item.id)
                            }
                        }
                        .padding(10)
                    }
                    .frame(width: 335)
                    .onChange(of: selectedID) { _, id in
                        if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                    }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 10) {
                        if let selected {
                            Text(selected.title)
                                .font(.system(size: 18, weight: .semibold))
                            if !selected.detailMetadataLine.isEmpty {
                                Text(selected.detailMetadataLine)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            ScrollView {
                                let bodySource = selected.bodyWithoutDuplicateTitle.isEmpty
                                    ? selected.text
                                    : selected.bodyWithoutDuplicateTitle
                                if bodySource.isEmpty {
                                    Text("—")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                } else {
                                    MarkdownMessageView(source: bodySource, baseFontSize: 13)
                                }
                            }
                            Spacer(minLength: 0)
                            HStack {
                                Spacer()
                                Button(tr("quickOpen.open")) { open(selected) }
                                    .buttonStyle(.borderedProminent)
                            }
                        } else {
                            ContentUnavailableView(
                                tr("quickOpen.empty"), systemImage: "note.text",
                                description: Text(tr("quickOpen.emptyHelp"))
                            )
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(width: 760, height: 500)
        .background(.regularMaterial)
        .onAppear {
            library.load()
            searchFocused = true
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard searchFocused else { return event }
                switch event.keyCode {
                case 125: moveSelection(1); return nil
                case 126: moveSelection(-1); return nil
                default: return event
                }
            }
        }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .onChange(of: query) { _, _ in selectedID = nil }
        .onExitCommand(perform: close)
    }

    private func tr(_ key: String) -> String { L10n.tr(key, language: language) }

    private func moveSelection(_ offset: Int) {
        guard !results.isEmpty else { return }
        let current = results.firstIndex(where: { $0.id == selectedID }) ?? 0
        let next = min(max(current + offset, 0), results.count - 1)
        selectedID = results[next].id
    }
}
