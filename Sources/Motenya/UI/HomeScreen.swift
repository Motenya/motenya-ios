#if canImport(UIKit)
import SwiftUI

struct HomeScreen: View {
    @StateObject private var model: HomeViewModel
    @Binding var path: [SupportRoute]
    @State private var browsing: IdentifiedURL?
    @Themed private var theme: SupportTheme

    init(context: SupportContext, path: Binding<[SupportRoute]>) {
        _model = StateObject(wrappedValue: HomeViewModel(context: context))
        _path = path
    }

    private var strings: Strings { model.context.strings }
    private var searching: Bool { !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                searchHeader
                if searching { searchResults } else { HintText(text: strings.text("search.hint")) }
                contactCard
                requestsSection
                links
            }
            .padding(Layout.screenPadding)
        }
        .supportScreen(theme)
        .brandedTitle(model.context.kbName, theme: theme)
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(item: $browsing) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private var searchHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(strings.text("home.title"))
                .font(theme.font(.title2, weight: .semibold))
                .foregroundStyle(theme.text)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.textMuted).accessibilityHidden(true)
                TextField(strings.text("search.placeholder"), text: $model.query)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .foregroundStyle(theme.text)
            }
            .supportField(theme)
        }
        .padding(.vertical, 4)
    }

    private var contactCard: some View {
        SupportCard {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(text: strings.text("home.stillNeedHelp"))
                Text(strings.text("home.contactHint")).font(theme.font(.subheadline)).foregroundStyle(theme.textMuted)
                Button(strings.text(model.mode == .chat ? "home.chat" : "home.message")) {
                    path.append(model.mode == .chat ? .chat : .newRequest)
                }
                .buttonStyle(PrimaryButtonStyle(theme: theme))
                .padding(.top, 12)
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private var requestsSection: some View {
        switch model.requests {
        case .hidden:
            EmptyView()
        case .loading:
            requestsHeader
            ProgressView().frame(maxWidth: .infinity)
        case .failed:
            requestsHeader
            ProblemText(text: strings.text("requests.failed"))
            Button(strings.text("retry")) { Task { await model.load() } }.foregroundStyle(theme.accentText)
        case .loaded(let tickets, let nextCursor):
            requestsHeader
            if tickets.isEmpty {
                HintText(text: strings.text("requests.empty"))
            } else {
                SupportCard {
                    ForEach(tickets) { ticket in
                        if ticket != tickets.first { CardDivider() }
                        NavigationLink(value: SupportRoute.thread(number: ticket.number)) {
                            TicketRow(ticket: ticket, strings: strings, locale: model.context.locale)
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if ticket == tickets.last, nextCursor != nil { Task { await model.loadMore() } }
                        }
                    }
                }
            }
        }
    }

    private var requestsHeader: some View {
        HStack {
            SectionTitle(text: strings.text("requests.title"))
            Spacer()
            if model.unreadCount > 0 {
                Text("\(model.unreadCount)")
                    .font(theme.font(.caption2, weight: .bold))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(theme.accent))
                    .accessibilityHidden(true)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var links: some View {
        if model.supportURL != nil || model.canForgetVisitor {
            HStack(spacing: 16) {
                if let url = model.supportURL {
                    Button(strings.text("requests.all")) { browsing = IdentifiedURL(url: url) }
                }
                if model.canForgetVisitor {
                    Button(strings.text("requests.notYou")) { Task { await model.forgetVisitor() } }
                }
            }
            .font(theme.font(.subheadline, weight: .medium))
            .foregroundStyle(theme.accentText)
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        switch model.search {
        case .idle, .searching:
            HStack(spacing: 8) {
                ProgressView()
                HintText(text: strings.text("search.searching"))
            }
        case .noResults(let query):
            HintText(text: strings.noResults(query))
        case .failed(let rateLimited):
            ProblemText(text: strings.text(rateLimited ? "search.rateLimited" : "search.failed"))
            Button(strings.text("retry")) { model.retrySearch() }.foregroundStyle(theme.accentText)
        case .results(let hits):
            HintText(text: strings.text("search.results"))
            SupportCard {
                ForEach(hits, id: \.self) { hit in
                    if hit != hits.first { CardDivider() }
                    if let seed = ArticleSeed(hit: hit) {
                        NavigationLink(value: SupportRoute.article(seed)) { SearchHitRow(hit: hit) }
                            .buttonStyle(.plain)
                    } else {
                        Button { browsing = IdentifiedURL(url: hit.url) } label: { SearchHitRow(hit: hit) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct TicketRow: View {
    @Themed private var theme: SupportTheme
    let ticket: TicketSummary
    let strings: Strings
    let locale: Locale

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(ticket.subject ?? strings.requestNumber(ticket.number))
                    .font(theme.font(.body, weight: ticket.status == .pending ? .semibold : .medium))
                    .foregroundStyle(theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 8) {
                    StatusChip(status: ticket.status, strings: strings)
                    Text(ticket.lastActivityAt.formatted(.dateTime.day().month().locale(locale)))
                        .font(theme.font(.footnote))
                        .foregroundStyle(theme.textMuted)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(theme.font(.footnote, weight: .semibold))
                .foregroundStyle(theme.textMuted)
                .accessibilityHidden(true)
        }
        .padding(16)
        .contentShape(Rectangle())
    }
}

private struct SearchHitRow: View {
    @Themed private var theme: SupportTheme
    let hit: SearchHit

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(hit.title).font(theme.font(.subheadline, weight: .semibold)).foregroundStyle(theme.accentText)
            Text(snippet).font(theme.font(.footnote)).foregroundStyle(theme.textMuted).lineLimit(3)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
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
