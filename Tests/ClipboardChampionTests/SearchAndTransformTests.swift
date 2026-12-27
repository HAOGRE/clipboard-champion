import XCTest
@testable import ClipboardChampion

@MainActor
final class SearchAndTransformTests: XCTestCase {
    func testTransformsCoreOperations() throws {
        let jsonItem = ClipboardItem(kind: .code, content: #"{"b":2,"a":1}"#, fingerprint: "j1")
        if case .success(let pretty) = PasteTransformKind.prettyJSON.apply(to: jsonItem) {
            XCTAssertTrue(pretty.contains("\n"))
            XCTAssertTrue(pretty.contains("\"a\" : 1"))
        } else {
            XCTFail("Expected prettyJSON success")
        }

        if case .success(let mini) = PasteTransformKind.minifyJSON.apply(to: jsonItem) {
            XCTAssertFalse(mini.contains("\n"))
        } else {
            XCTFail("Expected minifyJSON success")
        }

        let textItem = ClipboardItem(kind: .text, content: "hello world test", fingerprint: "t1")
        XCTAssertEqual(try PasteTransformKind.uppercase.apply(to: textItem).get(), "HELLO WORLD TEST")
        XCTAssertEqual(try PasteTransformKind.camelCase.apply(to: textItem).get(), "helloWorldTest")
        XCTAssertEqual(try PasteTransformKind.snakeCase.apply(to: textItem).get(), "hello_world_test")
        XCTAssertEqual(try PasteTransformKind.kebabCase.apply(to: textItem).get(), "hello-world-test")

        let b64 = try PasteTransformKind.base64Encode.apply(to: textItem).get()
        let b64Item = ClipboardItem(kind: .text, content: b64, fingerprint: "b1")
        XCTAssertEqual(try PasteTransformKind.base64Decode.apply(to: b64Item).get(), "hello world test")

        let encoded = try PasteTransformKind.urlEncode.apply(to: textItem).get()
        let encItem = ClipboardItem(kind: .text, content: encoded, fingerprint: "u1")
        XCTAssertEqual(try PasteTransformKind.urlDecode.apply(to: encItem).get(), "hello world test")

        let colorItem = ClipboardItem(kind: .color, content: "#6366F1", fingerprint: "c1")
        XCTAssertEqual(try PasteTransformKind.colorRGB.apply(to: colorItem).get(), "rgb(99, 102, 241)")
        XCTAssertTrue(try PasteTransformKind.colorSwiftUI.apply(to: colorItem).get().contains("Color("))

        let linesItem = ClipboardItem(kind: .text, content: "b\na\nb\n\nc", fingerprint: "l1")
        XCTAssertEqual(try PasteTransformKind.sortUniqueLines.apply(to: linesItem).get(), "a\nb\nc")

        let hash = try PasteTransformKind.sha256.apply(to: textItem).get()
        XCTAssertEqual(hash.count, 64)
    }

    func testBenchmark10000ItemsSearchAndMutation() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardChampionBench-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ClipboardStore(directory: dir)
        store.preferences.maxItems = 10_000
        store.flushSync()

        var seed: [ClipboardItem] = []
        seed.reserveCapacity(10_000)
        for i in 0..<10_000 {
            let isTarget = (i == 7777)
            let content = isTarget
                ? "func renderGlassPanelSurface() -> some View { // uniqueQuantumToken }"
                : "Clip entry #\(i) sample productivity note from workspace iteration"
            let kind: ClipKind = isTarget ? .code : (i % 5 == 0 ? .link : .text)
            let item = ClipboardItem(
                createdAt: Date(timeIntervalSinceNow: Double(-i * 3)),
                updatedAt: Date(timeIntervalSinceNow: Double(-i * 3)),
                kind: kind,
                content: content,
                sourceApp: i % 3 == 0 ? "Xcode" : (i % 3 == 1 ? "Safari" : "Terminal"),
                fingerprint: "bench-\(i)",
                metadata: isTarget ? ClipMetadata(detectedLanguage: "swift") : nil
            )
            seed.append(item)
        }
        let clipsURL = dir.appendingPathComponent("clips.json")
        try JSONEncoder().encode(seed).write(to: clipsURL, options: .atomic)

        let loadedStore = ClipboardStore(directory: dir)
        XCTAssertEqual(loadedStore.items.count, 10_000)

        let tSearchStart = CFAbsoluteTimeGetCurrent()
        let results = loadedStore.searchIndex.search(query: "uniqueQuantumToken", scope: .all, items: loadedStore.items)
        let searchMs = (CFAbsoluteTimeGetCurrent() - tSearchStart) * 1000.0
        XCTAssertEqual(results.count, 1)

        let tMutStart = CFAbsoluteTimeGetCurrent()
        loadedStore.markUsed(loadedStore.items[500])
        let mutMs = (CFAbsoluteTimeGetCurrent() - tMutStart) * 1000.0

        print(String(format: "BENCHMARK_10K_SEARCH: %.3f ms | BENCHMARK_10K_MARKUSED: %.3f ms", searchMs, mutMs))
        #if DEBUG
        XCTAssertLessThan(searchMs, 40.0)
        XCTAssertLessThan(mutMs, 10.0)
        #else
        XCTAssertLessThan(searchMs, 10.0)
        XCTAssertLessThan(mutMs, 5.0)
        #endif
    }
}
