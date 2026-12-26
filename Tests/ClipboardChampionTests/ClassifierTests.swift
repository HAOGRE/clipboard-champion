import XCTest
@testable import ClipboardChampion

final class ClassifierTests: XCTestCase {
    func testClassifiesFullURLAsLink() {
        let result = ClipboardClassifier.classify(text: "https://example.com/docs?q=1")
        XCTAssertEqual(result.kind, .link)
        XCTAssertEqual(result.sensitivity, .normal)
    }

    func testClassifiesHexColor() {
        XCTAssertEqual(ClipboardClassifier.classify(text: "#12aBef").kind, .color)
    }

    func testDetectsSecretAndStableFingerprint() {
        let secret = ClipboardClassifier.classify(text: "api key: sk_test_12345678901234567890")
        XCTAssertEqual(secret.sensitivity, .secret)
        XCTAssertEqual(ClipboardClassifier.fingerprint(kind: .text, content: "same"),
                       ClipboardClassifier.fingerprint(kind: .text, content: "same"))
    }
}
