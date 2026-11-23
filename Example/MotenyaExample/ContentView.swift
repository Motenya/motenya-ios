import Motenya
import SwiftUI

struct ContentView: View {
    let identityJWT: String?
    @State private var showsSupport = false
    @State private var status = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Open support") { showsSupport = true }
                    Button("Start a chat / new request") { present(.newRequest) }
                }
                Section {
                    Button("Unread count") { Task { await checkUnread() } }
                    if let identityJWT {
                        Button("Identify with the configured JWT") { Task { await identify(identityJWT) } }
                    }
                    Button("Log out", role: .destructive) { Task { await logOut() } }
                }
                if !status.isEmpty {
                    Section("Status") { Text(status) }
                }
            }
            .navigationTitle("Motenya example")
        }
        .sheet(isPresented: $showsSupport) {
            MotenyaSupportView(onClose: { showsSupport = false })
        }
    }

    /// The UIKit entry point, for apps without SwiftUI navigation.
    private func present(_ entry: MotenyaEntryPoint) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let root = scene?.keyWindow?.rootViewController else { return }
        Motenya.present(from: root, entry: entry)
    }

    private func checkUnread() async {
        do {
            let unread = try await Motenya.unreadCount()
            status = "Unread: \(unread.count), has requests: \(unread.hasTickets)"
        } catch {
            status = "Unread failed: \(error)"
        }
    }

    private func identify(_ jwt: String) async {
        do {
            try await Motenya.identify(jwt: jwt)
            status = "Identified"
        } catch {
            status = "Identify failed: \(error)"
        }
    }

    private func logOut() async {
        await Motenya.logout()
        status = "Logged out"
    }
}
