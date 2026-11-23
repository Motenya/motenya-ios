import Foundation

/// Home: KB search, the main action, and the user's requests.
@MainActor
final class HomeViewModel: ObservableObject {
    static let searchDebounce: Duration = .milliseconds(300)
    static let queryMax = 200

    enum SearchState: Equatable {
        case idle
        case searching
        case results([SearchHit])
        case noResults(query: String)
        case failed(rateLimited: Bool)
    }

    enum RequestsState: Equatable {
        /// Nothing to list: no requests from this device, and not identified.
        case hidden
        case loading
        case loaded([TicketSummary], nextCursor: String?)
        case failed
    }

    let context: SupportContext
    @Published var query = "" {
        didSet { if query != oldValue { scheduleSearch() } }
    }
    @Published private(set) var search: SearchState = .idle
    @Published private(set) var requests: RequestsState = .hidden
    @Published private(set) var unreadCount = 0
    /// "Not you?" is offered to an anonymous visitor with requests.
    @Published private(set) var canForgetVisitor = false
    private(set) var searchTask: Task<Void, Never>?

    init(context: SupportContext) {
        self.context = context
    }

    var mode: SupportMode { context.config.mode }
    var supportURL: URL? { context.config.supportUrl }

    // MARK: Requests

    func load() async {
        let credentials = context.api.credentials
        let identified = await credentials.isIdentified()
        let hasVisitor = await credentials.visitorToken() != nil
        var hasTickets = identified
        do {
            let unread = try await context.api.unread()
            unreadCount = unread.count
            hasTickets = hasTickets || unread.hasTickets
        } catch {
            // Without a count, list whatever this device may have.
            hasTickets = hasTickets || hasVisitor
        }
        canForgetVisitor = !identified && hasVisitor
        guard hasTickets else {
            requests = .hidden
            return
        }
        if case .loaded = requests {} else { requests = .loading }
        do {
            let page = try await context.api.tickets()
            requests = .loaded(page.items, nextCursor: page.nextCursor)
        } catch MotenyaError.credentialsLost {
            canForgetVisitor = false
            requests = .hidden
        } catch {
            requests = .failed
        }
    }

    func loadMore() async {
        guard case .loaded(let items, let cursor?) = requests else { return }
        guard let page = try? await context.api.tickets(after: cursor) else { return }
        requests = .loaded(items + page.items, nextCursor: page.nextCursor)
    }

    /// "Not you?": forget this device's anonymous visitor.
    func forgetVisitor() async {
        await context.api.forgetVisitor()
        unreadCount = 0
        canForgetVisitor = false
        requests = .hidden
    }

    // MARK: Search

    private func scheduleSearch() {
        searchTask?.cancel()
        let text = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.queryMax))
        guard !text.isEmpty else {
            searchTask = nil
            search = .idle
            return
        }
        let context = context
        searchTask = Task { [weak self] in
            do {
                try await context.runtime.sleeper.sleep(for: Self.searchDebounce)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.search = .searching
            let outcome: SearchState
            do {
                let hits = try await context.api.search(query: text, language: context.language)
                outcome = hits.isEmpty ? .noResults(query: text) : .results(hits)
            } catch MotenyaError.rateLimited {
                outcome = .failed(rateLimited: true)
            } catch {
                outcome = .failed(rateLimited: false)
            }
            guard !Task.isCancelled else { return }
            self?.search = outcome
        }
    }

    func retrySearch() {
        scheduleSearch()
    }
}
