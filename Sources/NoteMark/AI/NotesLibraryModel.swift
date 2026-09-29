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
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = search.isEmpty ? items : items.filter { $0.matches(search) }
        return Array(candidates.sorted { first, second in
            let left = first.title.range(of: search, options: [.anchored, .caseInsensitive]) != nil
            let right = second.title.range(of: search, options: [.anchored, .caseInsensitive]) != nil
            if left != right { return left }
            return first.title.localizedStandardCompare(second.title) == .orderedAscending
        }.prefix(limit))
    }
}
