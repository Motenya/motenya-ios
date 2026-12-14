import Combine
import Foundation
import Testing
@testable import Motenya

/// Combine's `objectWillChange` and SwiftUI's view diffing read stored fields by reflection. The
/// iOS 16/17 runtime has no metadata for `@MainActor` or typed-throws function types, so a stored
/// field of either kind crashes there (null type metadata). These only catch it when run on an
/// iOS 16/17 destination; elsewhere they pass either way.
@MainActor
@Suite("Reflection-safe stored fields")
struct ReflectionTests {
    @Test func viewModelsAndRuntimeReflect() throws {
        let runtime = try TestRuntime.make(transport: FakeTransport(routes: [:]))
        let support = SupportViewModel(runtime: { runtime })
        _ = support.objectWillChange
        reflectAll(support)

        let push = FakePush()
        let prompt = PushPromptModel(option: { push.prompt }, pushEnabled: true, authorizer: push, flags: DefaultsFlags(defaults: freshDefaults()))
        _ = prompt.objectWillChange
        reflectAll(prompt)

        reflectAll(runtime)
    }

    #if canImport(UIKit)
    @Test func supportViewReflects() {
        reflectAll(MotenyaSupportView(onClose: {}))
    }
    #endif

    /// Touches every stored field's type, recursively through structs and enums.
    private func reflectAll(_ value: Any, depth: Int = 0) {
        guard depth < 4 else { return }
        for child in Mirror(reflecting: value).children {
            _ = type(of: child.value)
            reflectAll(child.value, depth: depth + 1)
        }
    }
}
