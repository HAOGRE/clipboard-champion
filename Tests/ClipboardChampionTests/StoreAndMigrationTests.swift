import AppKit
import XCTest
@testable import ClipboardChampion

@MainActor
final class StoreAndMigrationTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardChampionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makePNGData(width: Int = 240, height: Int = 160) -> Data {
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSGradient(starting: .systemIndigo, ending: .systemCyan)?
            .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 35)
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            fatalError("Failed to synthesize test PNG")
        }
        return png
    }

    func testExternalBlobAndThumbnailCache() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ClipboardStore(directory: dir)
        let png = makePNGData(width: 320, height: 200)
        let info = try XCTUnwrap(store.blobCache.storeImage(data: png))
        XCTAssertGreaterThan(info.width, 0)
        XCTAssertGreaterThan(info.height, 0)
        XCTAssertGreaterThan(info.byteCount, 0)

        let item = ClipboardItem(
            kind: .image,
            content: "blob:\(info.blobKey)",
            fingerprint: ClipboardClassifier.fingerprint(kind: .image, content: info.blobKey),
            metadata: ClipMetadata(
                imageWidth: info.width,
                imageHeight: info.height,
                byteCount: info.byteCount,
                blobKey: info.blobKey,
                thumbKey: info.thumbKey
            )
        )
        store.add(item)

        XCTAssertNotNil(store.blobCache.thumbnail(for: item))
        XCTAssertNotNil(store.blobCache.fullImage(for: item))
        XCTAssertGreaterThan(store.blobCache.totalStorageBytes(), 0)

        // Cached hit latency check
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<1000 {
            _ = store.blobCache.thumbnail(for: item)
        }
        let avgMs = ((CFAbsoluteTimeGetCurrent() - start) * 1000.0) / 1000.0
        print(String(format: "BENCHMARK_THUMB_HIT_AVG: %.5f ms", avgMs))
        XCTAssertLessThan(avgMs, 0.05)

        // Deleting item removes orphaned blobs
        store.delete(item)
        XCTAssertEqual(store.items.count, 0)
    }

    func testMigratesLegacyBase64ImageClips() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let png = makePNGData(width: 120, height: 90)
        let base64 = png.base64EncodedString()
        XCTAssertGreaterThan(base64.count, 256)

        let legacyItem = ClipboardItem(
            kind: .image,
            content: base64,
            sourceApp: "Preview",
            fingerprint: "legacy-img-fp"
        )
        let clipsURL = dir.appendingPathComponent("clips.json")
        try JSONEncoder().encode([legacyItem]).write(to: clipsURL, options: .atomic)

        let store = ClipboardStore(directory: dir)
        XCTAssertEqual(store.items.count, 1)
        let migrated = try XCTUnwrap(store.items.first)
        XCTAssertTrue(migrated.content.hasPrefix("blob:"))
        XCTAssertNotNil(migrated.metadata?.blobKey)
        XCTAssertNotNil(store.blobCache.thumbnail(for: migrated))
    }

    func testDedupRetentionAndExportImportRoundTrip() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ClipboardStore(directory: dir)
        let oldDate = Date(timeIntervalSinceNow: -86400 * 10)
        let oldClip = ClipboardItem(
            createdAt: oldDate,
            updatedAt: oldDate,
            kind: .text,
            content: "Old expired clip",
            fingerprint: ClipboardClassifier.fingerprint(kind: .text, content: "Old expired clip")
        )
        let freshClip = ClipboardItem(
            kind: .text,
            content: "Fresh clip",
            fingerprint: ClipboardClassifier.fingerprint(kind: .text, content: "Fresh clip")
        )
        let pinnedOld = ClipboardItem(
            createdAt: oldDate,
            updatedAt: oldDate,
            kind: .text,
            content: "Pinned old clip",
            fingerprint: ClipboardClassifier.fingerprint(kind: .text, content: "Pinned old clip"),
            isPinned: true
        )

        store.add(oldClip)
        store.add(freshClip)
        store.add(pinnedOld)
        store.add(freshClip) // duplicate fingerprint should collapse
        XCTAssertEqual(store.items.count, 3)

        store.preferences.retentionDays = 7
        XCTAssertEqual(store.items.count, 2) // immediate enforcement on preference change
        XCTAssertTrue(store.items.contains(where: { $0.id == pinnedOld.id }))
        XCTAssertTrue(store.items.contains(where: { $0.id == freshClip.id }))
        // Chronological recency: newly copied item must appear BEFORE older pinned item
        XCTAssertEqual(store.items.first?.id, freshClip.id)
        XCTAssertEqual(store.items.last?.id, pinnedOld.id)

        // Toggling pin preserves chronological position
        store.togglePinned(pinnedOld)
        XCTAssertEqual(store.items.last?.id, pinnedOld.id)
        store.togglePinned(pinnedOld)
        XCTAssertTrue(store.items.contains(where: { $0.id == pinnedOld.id && $0.isPinned }))

        let exportURL = dir.appendingPathComponent("export.json")
        try store.export(to: exportURL)

        let dir2 = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir2) }
        let store2 = ClipboardStore(directory: dir2)
        try store2.importFrom(url: exportURL)
        XCTAssertEqual(store2.items.count, 2)

        // Removing excluded bundle ID clips
        let ignoredClip = ClipboardItem(
            kind: .text,
            content: "From ignored app",
            sourceBundleID: "com.example.ignored",
            fingerprint: "ignored-fp"
        )
        store2.add(ignoredClip)
        XCTAssertEqual(store2.removeItems(fromBundleIDs: ["com.example.ignored"]), 1)
        XCTAssertEqual(store2.items.count, 2)
    }
}
