#if canImport(UIKit)
import SwiftUI
import UIKit

/// The whole support UI: search, the main action (chat or a new request) and the user's requests.
///
/// ```swift
/// .sheet(isPresented: $showsSupport) { MotenyaSupportView(onClose: { showsSupport = false }) }
/// ```
public struct MotenyaSupportView: View {
    private let entry: MotenyaEntryPoint
    // Not `@MainActor` in storage: SwiftUI reflects view fields, and the iOS 16/17 runtime has no
    // metadata for global-actor function types. The view's init and body run on the main actor.
    private let onClose: (() -> Void)?
    @StateObject private var model = SupportViewModel()

    /// `onClose` adds a close button.
    public init(entry: MotenyaEntryPoint = .home, onClose: (@MainActor () -> Void)? = nil) {
        self.entry = entry
        self.onClose = onClose.map { close in { MainActor.assumeIsolated { close() } } }
    }

    public var body: some View {
        ThemedSupport {
            content
        }
        .task { await model.load() }
        .onDisappear {
            if case .ready(let context) = model.state { Task { await context.runtime.badge.refresh() } }
        }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            switch model.state {
            case .loading:
                NavigationStack {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .supportScreen(SupportTheme(dark: Self.dark))
                        .toolbar { closeButton(fallbackStrings) }
                }
            case .unavailable:
                placeholder(key: "support.unavailable", retry: false)
            case .failed:
                placeholder(key: "support.failed", retry: true)
            case .ready(let context):
                SupportNavigation(context: context, entry: entry) { closeButton(context.strings) }
                    .environment(\.locale, context.locale)
            }
        }
    }

    private func placeholder(key: String, retry: Bool) -> some View {
        let strings = fallbackStrings
        return NavigationStack {
            VStack(spacing: 16) {
                Text(strings.text(key)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                if retry {
                    Button(strings.text("retry")) { Task { await model.load() } }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .supportScreen(SupportTheme(dark: Self.dark))
            .toolbar { closeButton(strings) }
        }
    }

    /// Whether the app asked for dark mode; the placeholders follow the system otherwise.
    private static var dark: Bool { Motenya.appearance.colorMode == .dark }

    /// Before the KB's languages are known: the app's choice, else the device's.
    private var fallbackStrings: Strings {
        Strings(LanguageResolver.uiLanguage(for: Motenya.runtime?.configuration.language ?? Locale.preferredLanguages.first ?? "en"))
    }

    @ToolbarContentBuilder
    private func closeButton(_ strings: Strings) -> some ToolbarContent {
        if let onClose {
            ToolbarItem(placement: .cancellationAction) {
                Button(strings.text("close"), action: onClose)
            }
        }
    }
}

enum SupportRoute: Hashable {
    case newRequest
    case chat
    case thread(number: Int)
    /// A request just sent from the form, shown from what was sent until it reloads.
    case createdThread(TicketThread)
    /// A KB article, drawn natively; links to other articles push another.
    case article(ArticleSeed)
}

/// The navigation stack once the config is loaded.
struct SupportNavigation<Close: ToolbarContent>: View {
    let context: SupportContext
    @ToolbarContentBuilder let close: () -> Close
    @State private var path: [SupportRoute]

    init(context: SupportContext, entry: MotenyaEntryPoint, @ToolbarContentBuilder close: @escaping () -> Close) {
        self.context = context
        self.close = close
        _path = State(initialValue: Self.initialPath(entry, mode: context.config.mode))
    }

    var body: some View {
        NavigationStack(path: $path) {
            HomeScreen(context: context, path: $path)
                .toolbar(content: close)
                .navigationDestination(for: SupportRoute.self) { route in
                    switch route {
                    case .newRequest:
                        // The thread takes the form's place, so Back goes to where the form was opened from.
                        NewRequestScreen(context: context) { thread in
                            path.removeLast()
                            path.append(.createdThread(thread))
                        }
                    case .chat:
                        ChatScreen(context: context)
                    case .thread(let number):
                        ThreadScreen(model: ThreadViewModel(context: context, number: number))
                    case .createdThread(let thread):
                        ThreadScreen(model: ThreadViewModel(context: context, created: thread))
                    case .article(let seed):
                        ArticleScreen(model: ArticleViewModel(context: context, seed: seed)) { path.append(.article($0)) }
                    }
                }
        }
    }

    static func initialPath(_ entry: MotenyaEntryPoint, mode: SupportMode) -> [SupportRoute] {
        switch entry {
        case .home: []
        case .newRequest, .chat: [mode == .chat ? .chat : .newRequest]
        case .ticket(let number): [.thread(number: number)]
        }
    }
}

public extension Motenya {
    /// Presents the support UI modally over `viewController`, with a close button.
    static func present(from viewController: UIViewController, entry: MotenyaEntryPoint = .home) {
        let host = MotenyaHostingController(rootView: nil)
        // Bars, sheets and keyboards follow the app's choice too, not only the SwiftUI views.
        switch appearance.colorMode {
        case .system: break
        case .light: host.overrideUserInterfaceStyle = .light
        case .dark: host.overrideUserInterfaceStyle = .dark
        }
        host.rootView = MotenyaSupportView(entry: entry, onClose: { [weak host] in host?.dismiss(animated: true) })
        viewController.present(host, animated: true)
    }
}
#endif
