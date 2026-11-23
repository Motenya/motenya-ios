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
    private let onClose: (@MainActor () -> Void)?
    @StateObject private var model = SupportViewModel()

    /// `onClose` adds a close button.
    public init(entry: MotenyaEntryPoint = .home, onClose: (@MainActor () -> Void)? = nil) {
        self.entry = entry
        self.onClose = onClose
    }

    public var body: some View {
        Group {
            switch model.state {
            case .loading:
                NavigationStack {
                    ProgressView().toolbar { closeButton(fallbackStrings) }
                }
            case .unavailable:
                placeholder(key: "support.unavailable", retry: false)
            case .failed:
                placeholder(key: "support.failed", retry: true)
            case .ready(let context):
                SupportNavigation(context: context, entry: entry) { closeButton(context.strings) }
                    .tint(context.accent)
                    .environment(\.locale, context.locale)
            }
        }
        .task { await model.load() }
        .onDisappear {
            if case .ready(let context) = model.state { Task { await context.runtime.badge.refresh() } }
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
            .toolbar { closeButton(strings) }
        }
    }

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
                        NewRequestScreen(context: context) { number in
                            path.removeLast()
                            path.append(.thread(number: number))
                        }
                    case .chat:
                        ChatScreen(context: context)
                    case .thread(let number):
                        ThreadScreen(context: context, number: number)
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
        host.rootView = MotenyaSupportView(entry: entry, onClose: { [weak host] in host?.dismiss(animated: true) })
        viewController.present(host, animated: true)
    }
}
#endif
