import Motenya
import SwiftUI

@main
struct MotenyaExampleApp: App {
    private let setup: Result<ExampleConfig, any Error>

    init() {
        do {
            let config = try ExampleConfig.load()
            try Motenya.configure(
                widgetId: config.widgetId,
                appKey: config.appKey,
                baseURL: config.baseURL ?? Motenya.productionBaseURL,
                language: config.language?.isEmpty == false ? config.language : nil
            )
            setup = .success(config)
        } catch {
            setup = .failure(error)
        }
    }

    var body: some Scene {
        WindowGroup {
            switch setup {
            case .success(let config):
                ContentView(identityJWT: config.identityJWT?.isEmpty == false ? config.identityJWT : nil)
            case .failure(let error):
                Text(String(describing: error)).padding()
            }
        }
    }
}
