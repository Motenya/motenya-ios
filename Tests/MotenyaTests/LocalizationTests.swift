import Foundation
import Testing
@testable import Motenya

@Suite("Language choice and strings")
struct LocalizationTests {
    @Test func explicitLanguageWins() {
        #expect(LanguageResolver.contentLanguage(explicit: "ro", preferred: ["en-US"], kbLanguages: ["en"], kbDefault: "en") == "ro")
    }

    @Test func firstDeviceLanguageTheKBHas() {
        #expect(LanguageResolver.contentLanguage(explicit: nil, preferred: ["de-DE", "ro-RO", "en"], kbLanguages: ["en", "ro"], kbDefault: "en") == "ro")
        #expect(LanguageResolver.contentLanguage(explicit: nil, preferred: ["en_GB"], kbLanguages: ["ro", "en-US"], kbDefault: "ro") == "en-US")
    }

    @Test func otherwiseTheKBDefault() {
        #expect(LanguageResolver.contentLanguage(explicit: nil, preferred: ["fr"], kbLanguages: ["en", "ro"], kbDefault: "ro") == "ro")
    }

    @Test func uiLanguageFallsBackToEnglish() {
        #expect(LanguageResolver.uiLanguage(for: "ro-RO") == .ro)
        #expect(LanguageResolver.uiLanguage(for: "EN") == .en)
        #expect(LanguageResolver.uiLanguage(for: "pt-BR") == .pt)
        #expect(LanguageResolver.uiLanguage(for: "ja") == .en)
    }

    @Test func kbNameInLanguageThenDefaultThenFirst() throws {
        let config = try JSONDecoder.widgetAPI.decode(WidgetConfig.self, from: Data(Fixture.config().utf8))
        #expect(LanguageResolver.kbName(in: config, language: "ro-RO") == "Ajutor Acme")
        #expect(LanguageResolver.kbName(in: config, language: "de") == "Acme Help")
    }

    @Test func stringsLoadInBothLanguages() {
        let en = Strings(.en)
        let ro = Strings(.ro)
        #expect(en.text("status.pending") == "Awaiting your reply")
        #expect(ro.text("status.pending") == "Așteaptă răspunsul tău")
        #expect(en.status(.solved) == "Resolved")
        #expect(ro.status(.solved) == "Rezolvat")
        #expect(en.text("thread.markResolved") == "Mark as resolved")
        #expect(ro.text("thread.markResolved") == "Marchează ca rezolvat")
        #expect(en.requestNumber(7) == "Request #7")
        #expect(ro.requestNumber(7) == "Solicitarea #7")
        #expect(en.noResults("wifi") == "No articles match “wifi”.")
        #expect(ro.typing("Acme") == "Acme scrie…")
        #expect(en.backAt(weekday: "Monday", time: "09:00", timezone: nil) == "Back Monday at 09:00")
        #expect(ro.backAt(weekday: "luni", time: "09:00", timezone: "Europe/Bucharest") == "Revenim luni la 09:00 (ora Europe/Bucharest)")
        #expect(en.weekday(0) == "Sunday")
        #expect(ro.weekday(1) == "luni")
    }

    @Test func newLanguagesLoad() {
        #expect(Strings(.de).requestNumber(7) == "Anfrage #7")
        #expect(Strings(.fr).backAt(weekday: "lundi", time: "09:00", timezone: "Europe/Paris") == "De retour lundi à 09:00 (heure de Europe/Paris)")
        #expect(Strings(.hu).removeFile("a.pdf") == "a.pdf eltávolítása")
        #expect(Strings(.bg).status(.solved) == "Решена")
    }

    private static func table(_ language: String) throws -> [String: String] {
        let url = try #require(Bundle.module.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language))
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    /// `%@`, `%d`, `%1$@`… in order of appearance.
    private static func specifiers(_ value: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"%(\d+\$)?[@dlf]"#)
        return regex.matches(in: value, range: NSRange(value.startIndex..., in: value)).map { (value as NSString).substring(with: $0.range) }
    }

    @Test(arguments: UILanguage.allCases.filter { $0 != .en })
    func everyLanguageHasEnglishKeysAndSpecifiers(_ language: UILanguage) throws {
        let en = try Self.table("en")
        let other = try Self.table(language.rawValue)
        #expect(Set(other.keys) == Set(en.keys))
        for (key, value) in en {
            let expected = Self.specifiers(value)
            let actual = Self.specifiers(other[key] ?? "")
            // Positional arguments may be reordered; plain ones must match exactly.
            #expect(expected.allSatisfy { $0.contains("$") } ? Set(actual) == Set(expected) : actual == expected, "\(language.rawValue): \(key)")
        }
    }

    @Test func problemWording() {
        let en = Strings(.en)
        #expect(en.formProblem(.invalidInput(code: "EMAIL_INVALID", field: "email")) == "Check the email address.")
        #expect(en.formProblem(.invalidInput(code: "SUBJECT_EMPTY", field: "subject")) == "Enter a subject.")
        #expect(en.formProblem(.rateLimited(retryAfter: 60)) == "Too many requests. Wait a minute, then try again.")
        #expect(en.formProblem(.network) == "Your request couldn’t be sent. Try again in a moment.")
        #expect(en.actionProblem(.invalidInput(code: "BODY_EMPTY", field: nil)) == "Write your reply or attach a file.")
        #expect(en.actionProblem(.fileTooLarge) == "A file couldn’t be attached. Remove it and try again.")
        #expect(en.actionProblem(.notFound) == "This request isn’t available.")
    }

    @Test func inertHTMLHasAStrictPolicyFirst() {
        let page = InertHTML.page(for: "<p>Hi</p>")
        #expect(page.hasPrefix(#"<meta http-equiv="Content-Security-Policy" content="default-src 'none';"#))
        #expect(page.contains("script-src 'none'"))
        #expect(page.hasSuffix("<p>Hi</p>"))
    }
}
