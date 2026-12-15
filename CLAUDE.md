# motenya-ios

Native iOS support SDK (Swift Package `Motenya`, SwiftUI, iOS 16+): KB search, requests, threads and live chat over the widget Worker's JSON API, with app-key auth (`X-Motenya-App-Key`, no `Origin`). No third-party dependencies.

- Architecture & specs: [../docs](../docs) — ADRs in [`../docs/adr`](../docs/adr), plans in [`../docs/plan/kb`](../docs/plan/kb)
- Commands: `swift test` (non-UI code on macOS); `xcodebuild test -scheme Motenya -destination 'platform=iOS Simulator,name=<iPhone>'` (everything, on iOS); example app: `xcodebuild build -project Example/MotenyaExample.xcodeproj -scheme MotenyaExample -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO`
- Layout: `Networking` (routes, `APIClient`, 401/renewal), `Storage` (Keychain-backed `CredentialStore`), `Chat` (`ChatConnection` socket actor, typing throttle), `Push` (`PushRegistrar`, payload parsing, permission card, badge), `ViewModels` (`@MainActor` `ObservableObject`s, platform-neutral, unit-tested), `UI` (SwiftUI, `#if canImport(UIKit)`), `Resources/<lang>.lproj` (en, ro, de, fr, es, it, pt, hu, bg strings)
- Never log tokens, JWTs, the app key, emails, names or message text

## Other components
- [../motenya-widget](../motenya-widget) — the web widget and the API this SDK calls; `src/shared/config.ts` (answer shapes), `src/worker/api.ts` (routes, statuses) and `src/ui/i18n.ts` (wording) are the source of truth, mirrored here by hand
- [../motenya-data-plane](../motenya-data-plane) — behind the widget API: tickets, chat socket, the JWT check (`src/widget-api/jwt.ts`)
- [../motenya-android](../motenya-android) — the Android SDK; same concepts, kept in step with this one
- [../motenya-admin](../motenya-admin) — where tenants create the widget's mobile app keys (KB → Widget → Mobile apps)
