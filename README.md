# Motenya iOS SDK

Native support for your iOS app: help-center search, requests and their replies, and live chat, in SwiftUI. iOS 16+, Swift 6, no third-party dependencies.

## Install

Swift Package Manager: in Xcode, **File → Add Package Dependencies…** and enter `https://github.com/Motenya/motenya-ios`, or in `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Motenya/motenya-ios", from: "0.5.0"),
],
targets: [
    .target(name: "YourApp", dependencies: [.product(name: "Motenya", package: "motenya-ios")]),
]
```

## Configure

Create an app key in the admin: **Tickets → Mobile apps**. It gives you the widget id and the app key (the key is public: it ships in your app and only scopes it). Configure once at app start:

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
- `language` — the language for content and the SDK's own strings. Without it the SDK uses the first device language the KB has, else the KB's default. The SDK's strings come in English, Romanian, German, French, Spanish, Italian, Portuguese, Hungarian and Bulgarian (English for any other language).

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

## Styling

Support takes its look from your app, and you can override any part of it in code. Nothing
about the design is sent to Motenya. Each value comes from the first of:

1. `Motenya.appearance`, set in your app;
2. your app's theme: its `AccentColor` asset and the system colours (background, label, secondary
   label, separator, red), in the light or dark mode support is shown in;
3. Motenya's defaults, the web widget's.

A theme colour that wouldn't read (a grey accent, text too close to the background) is skipped
for the next one. A colour you set yourself is always used.

```swift
Motenya.appearance = MotenyaAppearance(
    light: MotenyaColors(accent: Color("Brand"), background: .white),
    dark: MotenyaColors(accent: Color("BrandLight")),
    colorMode: .system, // .light / .dark if your app has its own switch
    radius: 16,
    fontName: "Inter",  // a font your app bundles; scales with Dynamic Type
    fontSize: 16,       // body size; headings scale with it
    logo: Image("Logo") // in the header instead of the KB's name
)
```

The colour tokens match the web widget's `--motenya-*` CSS properties and the Android SDK's:
`accent`, `onAccent`, `accentText`, `text`, `textMuted`, `background`, `surface`, `border`,
`danger`. `onAccent` and `accentText` default to whatever reads on the accent and on the
background (WCAG 4.5:1).

`logo` replaces the knowledge base's name in the header of the start screen and the chat; the name
stays its accessibility label. An asset with a dark appearance follows support's own mode, even
when `colorMode` overrides the system; `logoDark` sets a separate one instead. It's drawn 28 pt
high, at most 180 pt wide. With `colorMode` set, `Motenya.present` also switches the bars and
keyboard; inside your own SwiftUI hierarchy, `MotenyaSupportView` switches its own views.
`Motenya.accentColor` still works but is deprecated.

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

Or give it a provider, and the SDK signs the user in itself: before a request when there is no live session yet (the unread count and push registration included, before support was ever opened), when the session expired, and when the API ended it. Concurrent requests share one call, a request that failed because the session ended is retried once, and a provider that throws (nobody signed in) leaves the user anonymous:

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

## Push notifications

Optional; nothing is pushed until both sides opt in.

**Tenant side.** In the admin, **Tickets → Mobile apps**, turn push on for the app and upload its APNs credentials. The same screen sets whether replies to conversations started in the app are also emailed (off by default) and whether notifications show a preview of the reply.

**App side.** Add the *Push Notifications* capability, then forward the token and the notification callbacks:

```swift
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Motenya.registerDeviceToken(deviceToken)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if await Motenya.handleNotificationResponse(response) { return }   // opens support on that ticket
        // your own notifications
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await Motenya.notificationPresentationOptions(for: notification) ?? [.banner, .sound]
    }
}
```

(The two notification methods are `nonisolated` because the system calls them off the main actor; the Motenya helpers are made for that.)

- `registerDeviceToken(_:)` keeps the token in the Keychain and registers the device once the user has a request, a chat or a signed-in session, and again whenever that changes. It is safe to call on every launch, and before `configure` (the token is registered once configured). If push is off for the app, the token is kept and registered when it is turned on.
- `await Motenya.unregisterDeviceToken()` stops Motenya pushes to this device. `logout()` removes the registration itself (the token stays on the device for whoever uses support next).
- `Motenya.isMotenyaNotification(userInfo)` tells Motenya's notifications from yours.
- `notificationPresentationOptions(for:)` returns `[]` while support is showing that ticket, so the user is not notified about what they are reading.

**Asking for permission.** By default your app asks. With

```swift
Motenya.pushPermissionPrompt = .afterFirstRequest
```

support shows an inline "Get notified when we reply?" card right after the user's first request (at the top of the new request's thread) or chat message, only when push is on for the app and the user has not decided yet. Only its **Turn on** shows the system prompt (then `registerForRemoteNotifications()`, so the token reaches your app delegate as usual). It is shown at most once per install.

**Badge.** With `Motenya.showsUnreadBadge = true`, the device registers for badge updates and the SDK keeps the app icon badge equal to the unread count when support opens or closes and after a thread is read. Off by default: the SDK then never touches the badge.

**Email.** When the tenant has not turned on emailed replies for the app, the chat does not offer "Get replies by email" and says "we'll reply here" instead of promising email. The request form still asks an anonymous user for an email, as it identifies them.

**Privacy.** Whether the notification shows the first words of the reply on the lock screen, or a generic "You have a new reply", is the tenant's choice in the admin. The device token is never logged.

## Privacy

- Tokens (visitor token, session token and expiry, last chat number) are kept in the Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, scoped by widget id. Keychain items outlive an uninstall on iOS, so on the first launch after an install the SDK wipes the widget's items and records that in `UserDefaults` (`app.motenya.sdk.installed.<widgetId>`, no personal data): a reinstalled app starts anonymous. Call `logout()` when your user signs out.
- TLS only (plain `http` is accepted for `localhost` alone). No cookies, no HTTP cache.
- The SDK never logs tokens, JWTs, the app key, emails, names or message text. No analytics.
- Email-type (`html`) messages render in a web view with JavaScript off, a non-persistent data store, a Content-Security-Policy that blocks every network load, and links opened outside the app.
- Search hits open the article in the SDK, drawn natively; links to other articles of the KB open there too, other links, files and "Open in browser" in `SFSafariViewController`, YouTube videos in the YouTube app or Safari. Attachments are fetched with the user's credential and offered through the share sheet.
- The package ships a privacy manifest (`PrivacyInfo.xcprivacy`) that Xcode merges into your app's privacy report: no tracking; name, email, user ID, push token, support messages and attached photos are collected for app functionality and linked to the user; `UserDefaults` (CA92.1) and system uptime for elapsed time (35F9.1) are the required-reason APIs used.

## Example app

`Example/MotenyaExample.xcodeproj`: copy `Example/MotenyaExample/Config.example.plist` to `Config.local.plist` (gitignored), fill in the widget id and app key (and optionally a JWT to try `identify`), and run.

## Development

```sh
swift test                                                                  # non-UI code, on macOS
xcodebuild test -scheme Motenya -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild test -scheme Motenya -destination 'platform=iOS Simulator,OS=17.4,name=iPhone 15 Pro'  # iOS 17: catches runtime-metadata crashes
xcodebuild build -project Example/MotenyaExample.xcodeproj -scheme MotenyaExample \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

## Releasing

Swift Package Manager installs straight from this repo, so a release is a semver tag without a `v`
(`gh release create 0.2.0 --target main`). Never move or delete a published tag: Xcode caches
resolved versions, so fix forward with a new version.

## License

Apache License 2.0, see [LICENSE](LICENSE).
