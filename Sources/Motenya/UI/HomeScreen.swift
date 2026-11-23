#if canImport(UIKit)
import SwiftUI

struct HomeScreen: View {
    @StateObject private var model: HomeViewModel
    @Binding var path: [SupportRoute]
    @State private var browsing: IdentifiedURL?

    init(context: SupportContext, path: Binding<[SupportRoute]>) {
        _model = StateObject(wrappedValue: HomeViewModel(context: context))
        _path = path
    }

    private var strings: Strings { model.context.strings }

    var body: some View {
        List {
            if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                mainAction
                requestsSection
                links
            } else {
                searchSection
            }
        }
        .navigationTitle(model.context.kbName)
        .searchable(text: $model.query, prompt: strings.text("search.placeholder"))
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(item: $browsing) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private var mainAction: some View {
        Section {
            Button {
                path.append(model.mode == .chat ? .chat : .newRequest)
            } label: {
                Label(
                    strings.text(model.mode == .chat ? "home.chat" : "home.message"),
                    systemImage: model.mode == .chat ? "bubble.left.and.bubble.right" : "square.and.pencil"
                )
                .font(.headline)
            }
        }
    }

    @ViewBuilder
    private var requestsSection: some View {
        switch model.requests {
        case .hidden:
            EmptyView()
        case .loading:
            Section(header: requestsHeader) { ProgressView().frame(maxWidth: .infinity) }
        case .failed:
            Section(header: requestsHeader) {
                Text(strings.text("requests.failed")).foregroundStyle(.secondary)
                Button(strings.text("retry")) { Task { await model.load() } }
            }
        case .loaded(let tickets, let nextCursor):
            Section(header: requestsHeader) {
                if tickets.isEmpty {
                    Text(strings.text("requests.empty")).foregroundStyle(.secondary)
                }
                ForEach(tickets) { ticket in
                    NavigationLink(value: SupportRoute.thread(number: ticket.number)) {
                        TicketRow(ticket: ticket, strings: strings, locale: model.context.locale)
                    }
                    .onAppear {
                        if ticket == tickets.last, nextCursor != nil { Task { await model.loadMore() } }
                    }
                }
            }
        }
    }

    private var requestsHeader: some View {
        HStack {
            Text(strings.text("requests.title"))
            if model.unreadCount > 0 {
                Text("\(model.unreadCount)")
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor))
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var links: some View {
        if model.supportURL != nil || model.canForgetVisitor {
            Section {
                if let url = model.supportURL {
                    Button(strings.text("requests.all")) { browsing = IdentifiedURL(url: url) }
                }
                if model.canForgetVisitor {
                    Button(strings.text("requests.notYou")) { Task { await model.forgetVisitor() } }
                }
            }
        }
    }

    @ViewBuilder
    private var searchSection: some View {
        switch model.search {
        case .idle, .searching:
            HStack(spacing: 8) {
                ProgressView()
                Text(strings.text("search.searching")).foregroundStyle(.secondary)
            }
        case .noResults(let query):
            Text(strings.noResults(query)).foregroundStyle(.secondary)
        case .failed(let rateLimited):
            Text(strings.text(rateLimited ? "search.rateLimited" : "search.failed")).foregroundStyle(.secondary)
            Button(strings.text("retry")) { model.retrySearch() }
        case .results(let hits):
            Section(strings.text("search.results")) {
                ForEach(hits, id: \.self) { hit in
                    Button { browsing = IdentifiedURL(url: hit.url) } label: { SearchHitRow(hit: hit) }
                }
            }
        }
    }
}

private struct TicketRow: View {
    let ticket: TicketSummary
    let strings: Strings
    let locale: Locale

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ticket.subject ?? strings.requestNumber(ticket.number))
                .font(.body.weight(ticket.status == .pending ? .semibold : .regular))
                .lineLimit(2)
            Text("\(strings.status(ticket.status)) · \(ticket.lastActivityAt.formatted(.dateTime.day().month().hour().minute().locale(locale)))")
                .font(.caption)
                .foregroundStyle(ticket.status == .pending ? Color.accentColor : .secondary)
        }
    }
}

private struct SearchHitRow: View {
    let hit: SearchHit

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(hit.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
            Text(snippet).font(.caption).foregroundStyle(.secondary).lineLimit(3)
        }
    }

    private var snippet: AttributedString {
        hit.snippet.reduce(into: AttributedString()) { text, segment in
            var run = AttributedString(segment.text)
            if segment.highlighted {
                run.inlinePresentationIntent = .stronglyEmphasized
            }
            text += run
        }
    }
}

struct IdentifiedURL: Identifiable {
    let url: URL
    var id: URL { url }
}
#endif
