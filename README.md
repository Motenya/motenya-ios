# Motenya iOS SDK

Native support for your iOS app: help-center search, requests and their replies, and live chat, in SwiftUI. iOS 16+, Swift 6, no third-party dependencies.

## Install

Swift Package Manager: in Xcode, **File → Add Package Dependencies…** and enter `https://github.com/Motenya/motenya-ios`, or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Motenya/motenya-ios", from: "1.0.0"),
],
targets: [
    .target(name: "YourApp", dependencies: [.product(name: "Motenya", package: "motenya-ios")]),
]
```

## Configure

Create an app key in the admin: **KB → Widget → Mobile apps**. It gives you the widget id and the app key (the key is public: it ships in your app and only scopes it). Configure once at app start:

```swift
import Motenya

@main
struct MyApp: App {
    init() {
        try? Motenya.configure(widgetId: "YOUR_WIDGET_ID", appKey: "YOUR_APP_KEY")
    }
    // …
}
```

`configure` throws `MotenyaError.invalidConfiguration` for an empty id or key, or a base URL that is not `https`.

- `baseURL` — defaults to production, `https://widget.motenya.app`. The development environment is `Motenya.developmentBaseURL` (`https://widget.motenya.ro`).
- `language` — the language for content and the SDK's own strings. Without it the SDK uses the first device language the KB has, else the KB's default. The SDK's strings come in English and Romanian (English for any other language).

A 403 means the app key is wrong or the widget is not set up for this app; the SDK logs a fault (never the key) under the `app.motenya.sdk` subsystem.

## Show support

SwiftUI:

```swift
.sheet(isPresented: $showsSupport) {
    MotenyaSupportView(onClose: { showsSupport = false })
}
```

UIKit:

```swift
Motenya.present(from: viewController)
```

Both take an entry point:

| Entry | Opens |
| --- | --- |
| `.home` (default) | Search, "Chat with us" / "Send us a message", the user's requests |
| `.newRequest` | The request form (tickets mode) or the chat (chat mode) |
| `.chat` | The chat (chat mode) or the request form (tickets mode) |
| `.ticket(number:)` | One of the user's requests |

```swift
MotenyaSupportView(entry: .ticket(number: 42))
Motenya.present(from: viewController, entry: .chat)
```

The accent colour comes from the widget's settings; light and dark follow the system.

## Identify users

Anonymous users work out of the box: their first request or chat hands the SDK a visitor token, kept in the Keychain. To show signed-in users all their requests, sign them in with a JWT from **your backend**, signed (HS256) with the widget's identity secret from the admin. Claims: `user_id` and/or `email`, optional `name`, and `exp`.

```swift
do {
    try await Motenya.identify(jwt: jwtFromYourBackend)
} catch MotenyaError.signatureExpired {
    // ask your backend for a fresh token
} catch {
    // .signatureInvalid, .identityMissing, .identityMismatch, .network, …
}
```

So the SDK can renew a session that expired or ended, give it a provider; it is called at most once per renewal, and a request that failed because the session ended is retried once:

```swift
Motenya.jwtProvider = { try await MyBackend.shared.motenyaJWT() }
```

A server-side example (Node, no dependencies); never put the identity secret in the app:

```js
import { createHmac } from 'node:crypto'

const segment = (value) => Buffer.from(JSON.stringify(value)).toString('base64url')

export function motenyaJWT(user) {
  const header = segment({ alg: 'HS256', typ: 'JWT' })
  const payload = segment({ user_id: user.id, email: user.email, name: user.name, exp: Math.floor(Date.now() / 1000) + 600 })
  const signature = createHmac('sha256', process.env.MOTENYA_IDENTITY_SECRET).update(`${header}.${payload}`).digest('base64url')
  return `${header}.${payload}.${signature}`
}
```

## Log out

```swift
await Motenya.logout()
```

Ends the session and forgets the anonymous visitor on the server, then wipes the tokens, the remembered chat and downloaded attachments from the device. Call it when your user signs out.

## Unread count

```swift
let unread = try await Motenya.unreadCount()
badge = unread.count          // requests with a team reply not opened yet
showsHelpEntry = unread.hasTickets
```

## Privacy

- Tokens (visitor token, session token and expiry, last chat number) are kept in the Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, scoped by widget id. Keychain items outlive an uninstall on iOS, so on the first launch after an install the SDK wipes the widget's items and records that in `UserDefaults` (`app.motenya.sdk.installed.<widgetId>`, no personal data): a reinstalled app starts anonymous. Call `logout()` when your user signs out.
- TLS only (plain `http` is accepted for `localhost` alone). No cookies, no HTTP cache.
- The SDK never logs tokens, JWTs, the app key, emails, names or message text. No analytics.
- Email-type (`html`) messages render in a web view with JavaScript off, a non-persistent data store, a Content-Security-Policy that blocks every network load, and links opened outside the app.
- Article links open in `SFSafariViewController`; attachments are fetched with the user's credential and offered through the share sheet.

## Example app

`Example/MotenyaExample.xcodeproj`: copy `Example/MotenyaExample/Config.example.plist` to `Config.local.plist` (gitignored), fill in the widget id and app key (and optionally a JWT to try `identify`), and run.

## Development

```sh
swift test                                                                  # non-UI code, on macOS
xcodebuild test -scheme Motenya -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild build -project Example/MotenyaExample.xcodeproj -scheme MotenyaExample \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```
