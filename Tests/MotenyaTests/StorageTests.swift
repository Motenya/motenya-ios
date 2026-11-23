import Foundation
import os
import Testing
@testable import Motenya

@Suite("Token storage")
struct StorageTests {
    @Test func keysAreScopedByWidget() async {
        let store = InMemorySecureStore()
        let a = CredentialStore(store: store, widgetId: "a")
        let b = CredentialStore(store: store, widgetId: "b")
        await a.setVisitorToken(Token.visitor)
        #expect(await b.visitorToken() == nil)
        #expect(Set(store.snapshot.keys) == ["a.visitor"])
    }

    @Test func survivesANewInstance() async {
        let store = InMemorySecureStore()
        let first = CredentialStore(store: store, widgetId: "w")
        await first.setVisitorToken(Token.visitor)
        await first.setSession(token: Token.session, expiresAt: .distantFuture)
        await first.rememberChat(number: 5)
        await first.markEmailKnown()
        let second = CredentialStore(store: store, widgetId: "w")
        #expect(await second.credential() == .session(Token.session))
        #expect(await second.visitorToken() == Token.visitor)
        #expect(await second.chatMemory() == ChatMemory(number: 5, emailKnown: true))
    }

    @Test func sessionExpires() async {
        let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1000))
        let store = CredentialStore(store: InMemorySecureStore(), widgetId: "w", now: { clock.withLock { $0 } })
        await store.setVisitorToken(Token.visitor)
        await store.setSession(token: Token.session, expiresAt: Date(timeIntervalSince1970: 2000))
        #expect(await store.credential() == .session(Token.session))
        clock.withLock { $0 = Date(timeIntervalSince1970: 2000) }
        #expect(await store.credential() == .visitor(Token.visitor))
        #expect(await store.dropExpiredSession())
        #expect(await store.dropExpiredSession() == false)
    }

    @Test func dropsOnlyTheTokenThatFailed() async {
        let store = CredentialStore(store: InMemorySecureStore(), widgetId: "w")
        await store.setVisitorToken(Token.renewed)
        await store.dropVisitorToken(ifEqualTo: Token.visitor)
        #expect(await store.visitorToken() == Token.renewed)
        await store.setSession(token: Token.renewed, expiresAt: .distantFuture)
        await store.dropSession(ifEqualTo: Token.session)
        #expect(await store.isIdentified())
    }

    @Test func wipeClearsEverything() async {
        let backing = InMemorySecureStore()
        let store = CredentialStore(store: backing, widgetId: "w")
        await store.setVisitorToken(Token.visitor)
        await store.setSession(token: Token.session, expiresAt: .distantFuture)
        await store.rememberChat(number: 1)
        await store.wipe()
        #expect(backing.snapshot.isEmpty)
        #expect(await store.credential() == nil)
        #expect(await store.chatMemory() == .empty)
    }

    @Test func attachmentFileNamesAreSafe() throws {
        #expect(AttachmentFileCache.safeName("../../etc/passwd") == "passwd")
        #expect(AttachmentFileCache.safeName("..") == "file")
        #expect(AttachmentFileCache.safeName(".hidden") == "hidden")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = AttachmentFileCache(widgetId: "w", root: root)
        let url = try cache.save(Data([1]), attachmentId: "att_1", filename: "a.pdf")
        #expect(url.lastPathComponent == "a.pdf")
        #expect(url.path.hasPrefix(cache.directory.path))
        cache.wipe()
        #expect(FileManager.default.fileExists(atPath: url.path) == false)
    }
}


@Suite("First launch after install")
struct InstallGuardTests {
    private func filledStore() -> InMemorySecureStore {
        InMemorySecureStore([
            "w.visitor": Data("v".utf8),
            "w.session": Data("s".utf8),
            "w.chat": Data("c".utf8),
            "other.visitor": Data("o".utf8),
        ])
    }

    @Test func wipesThisWidgetsItemsOnceThenSetsTheFlag() {
        let store = filledStore()
        let defaults = freshDefaults()
        InstallGuard.wipeIfFirstLaunch(store: store, widgetId: "w", defaults: defaults)
        #expect(Set(store.snapshot.keys) == ["other.visitor"])
        #expect(defaults.bool(forKey: InstallGuard.flagKey(widgetId: "w")))

        try? store.set(Data("new".utf8), for: "w.visitor")
        InstallGuard.wipeIfFirstLaunch(store: store, widgetId: "w", defaults: defaults)
        #expect(store.snapshot["w.visitor"] == Data("new".utf8))
    }

    @Test func runtimeWipesOnFirstLaunchOnly() async throws {
        let store = filledStore()
        let defaults = freshDefaults()
        let configuration = try TestRuntime.configuration()
        func runtime() -> MotenyaRuntime {
            MotenyaRuntime(
                configuration: configuration, transport: FakeTransport(routes: [:]), store: store,
                socketFactory: FakeSocketFactory([]), sleeper: FakeSleeper(), push: FakePush().options, defaults: defaults, jwtSource: nil
            )
        }
        try store.set(Data(Token.visitor.utf8), for: "\(TestRuntime.widgetId).visitor")
        let first = runtime()
        #expect(await first.api.credentials.visitorToken() == nil)
        await first.api.credentials.setVisitorToken(Token.visitor)
        let second = runtime()
        #expect(await second.api.credentials.visitorToken() == Token.visitor)
    }

    @Test func keysCoverEverySlot() {
        #expect(CredentialStore.storageKeys(widgetId: "w") == ["w.visitor", "w.session", "w.chat", "w.pushToken"])
    }
}
