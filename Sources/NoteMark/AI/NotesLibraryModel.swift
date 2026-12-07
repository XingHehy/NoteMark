import Combine
import Foundation

@MainActor
final class NotesLibraryModel: ObservableObject {
    static let shared = NotesLibraryModel()

    @Published private(set) var items: [NotesSearchItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    private var hasLoaded = false

    private init() {}

    func load(force: Bool = false) {
        guard !isLoading, force || !hasLoaded else { return }
        isLoading = true
        errorMessage = nil
        Task {
            do {
                items = try await NotesSearchService.load()
                hasLoaded = true
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    func matches(_ query: String, limit: Int = 60) -> [NotesSearchItem] {
        Self.filterAndSort(items, query: query, limit: limit)
    }

    nonisolated static func filterAndSort(
        _ items: [NotesSearchItem],
        query: String,
        limit: Int = 60
    ) -> [NotesSearchItem] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else {
            return Array(items.sorted { $0.precedesInDefaultOrder($1) }.prefix(limit))
        }
        let candidates = items.filter { $0.matches(search) }
        return Array(candidates.sorted { first, second in
            let leftTier = matchTier(for: first, query: search)
            let rightTier = matchTier(for: second, query: search)
            if leftTier != rightTier { return leftTier < rightTier }
            return first.precedesInDefaultOrder(second)
        }.prefix(limit))
    }

    private nonisolated static func matchTier(for item: NotesSearchItem, query: String) -> Int {
        if item.title.range(of: query, options: [.anchored, .caseInsensitive]) != nil {
            return 0
        }
        if item.title.localizedStandardContains(query) {
            return 1
        }
        return 2
    }
}
