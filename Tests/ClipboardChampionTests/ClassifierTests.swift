import XCTest
@testable import ClipboardChampion

final class ClassifierTests: XCTestCase {
    func testClassifiesFullURLAsLink() {
        let result = ClipboardClassifier.classify(text: "https://example.com/docs?q=1")
        XCTAssertEqual(result.kind, .link)
        XCTAssertEqual(result.sensitivity, .normal)

        let analyzed = ClipboardClassifier.analyze(text: "https://github.com/HAOGRE/clipboard-champion/pull/42?tab=files")
        XCTAssertEqual(analyzed.kind, .link)
        XCTAssertEqual(analyzed.metadata.urlHost, "github.com")
    }

    func testClassifiesHexColor() {
        XCTAssertEqual(ClipboardClassifier.classify(text: "#12aBef").kind, .color)
        XCTAssertEqual(ClipboardClassifier.analyze(text: "rgb(99, 102, 241)").kind, .color)
        XCTAssertEqual(ClipboardClassifier.analyze(text: "hsl(239, 84%, 67%)").kind, .color)
    }

    func testDetectsSecretAndStableFingerprint() {
        let secret = ClipboardClassifier.classify(text: "api key: sk_test_12345678901234567890")
        XCTAssertEqual(secret.sensitivity, .secret)
        XCTAssertEqual(secret.kind, .text)
        XCTAssertEqual(
            ClipboardClassifier.fingerprint(kind: .text, content: "same"),
            ClipboardClassifier.fingerprint(kind: .text, content: "same")
        )
    }

    func testDetectsModernSecrets() {
        XCTAssertEqual(ClipboardClassifier.sensitivity(for: "AKIAIOSFODNN7EXAMPLE"), .secret)
        XCTAssertEqual(ClipboardClassifier.sensitivity(for: "ghp_1234567890abcdefghijklmnopqrstuvwxyz"), .secret)
        XCTAssertEqual(ClipboardClassifier.sensitivity(for: "sk-proj-1234567890abcdefghijklmno"), .secret)
        XCTAssertEqual(ClipboardClassifier.sensitivity(for: "xoxb-1234567890-abcdef"), .secret)
        XCTAssertEqual(ClipboardClassifier.sensitivity(for: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"), .secret)
        // Ensure CLI flags, paths, and bare UUIDs are never falsely flagged as sensitive
        XCTAssertEqual(ClipboardClassifier.sensitivity(for: "--conversation=8acbb1bb-8309-47e1-a09d-6a58f0379dd2"), .normal)
        XCTAssertEqual(ClipboardClassifier.sensitivity(for: "8acbb1bb-8309-47e1-a09d-6a58f0379dd2"), .normal)
        XCTAssertEqual(ClipboardClassifier.sensitivity(for: "/Volumes/UPS/Github/acpp/Sources/ClipboardChampion"), .normal)
    }

    func testDetectsCodeLanguages() {
        let swift = ClipboardClassifier.analyze(text: "import SwiftUI\nstruct ContentView: View {\n    var body: some View { Text(\"Hi\") }\n}")
        XCTAssertEqual(swift.kind, .code)
        XCTAssertEqual(swift.metadata.detectedLanguage, "swift")

        let json = ClipboardClassifier.analyze(text: "{\n  \"name\": \"Clipboard Champion\",\n  \"fast\": true\n}")
        XCTAssertEqual(json.kind, .code)
        XCTAssertEqual(json.metadata.detectedLanguage, "json")

        let sql = ClipboardClassifier.analyze(text: "SELECT id, content FROM clips WHERE is_pinned = 1 ORDER BY updated_at DESC;")
        XCTAssertEqual(sql.kind, .code)
        XCTAssertEqual(sql.metadata.detectedLanguage, "sql")

        let prose = ClipboardClassifier.analyze(text: "Remember to pick up groceries after the design review meeting tomorrow afternoon.")
        XCTAssertEqual(prose.kind, .text)
    }

    func testBackwardCompatibleLegacyJSONDecoding() throws {
        let legacyItemJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "createdAt": 700000000,
          "updatedAt": 700000000,
          "kind": "text",
          "content": "Legacy clip payload",
          "fingerprint": "deadbeef",
          "isPinned": true,
          "isFavorite": false,
          "tags": [],
          "sensitivity": "normal",
          "usageCount": 3
        }
        """.data(using: .utf8)!

        let item = try JSONDecoder().decode(ClipboardItem.self, from: legacyItemJSON)
        XCTAssertEqual(item.content, "Legacy clip payload")
        XCTAssertTrue(item.isPinned)
        XCTAssertNil(item.metadata)

        let legacyPrefsJSON = """
        {
          "maxItems": 500,
          "ignoreSensitive": true,
          "retentionDays": 7,
          "launchAtLogin": false,
          "hotKeyCode": 9,
          "hotKeyModifiers": 768,
          "excludedBundleIDs": ["com.1password.1password"],
          "showImages": true
        }
        """.data(using: .utf8)!

        let prefs = try JSONDecoder().decode(ClipboardPreferences.self, from: legacyPrefsJSON)
        XCTAssertEqual(prefs.maxItems, 500)
        XCTAssertTrue(prefs.pasteByDefault)
        XCTAssertFalse(prefs.plainTextByDefault)
    }
}
