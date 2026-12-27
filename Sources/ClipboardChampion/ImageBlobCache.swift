import AppKit
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
public final class ImageBlobCache {
    public struct StoredImageInfo: Sendable {
        public let blobKey: String
        public let thumbKey: String
        public let width: Int
        public let height: Int
        public let byteCount: Int

        public init(blobKey: String, thumbKey: String, width: Int, height: Int, byteCount: Int) {
            self.blobKey = blobKey
            self.thumbKey = thumbKey
            self.width = width
            self.height = height
            self.byteCount = byteCount
        }
    }

    public static let thumbnailMaxPixelSize = 160

    private let rootDirectory: URL
    private let blobsDirectory: URL
    private let thumbsDirectory: URL
    private let fileManager = FileManager.default

    private let thumbCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 512
        return cache
    }()

    private let fullCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        return cache
    }()

    private let appIconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()

    private let fileIconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()

    private var missingBundleIDs: Set<String> = []

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
        self.blobsDirectory = rootDirectory.appendingPathComponent("blobs", isDirectory: true)
        self.thumbsDirectory = rootDirectory.appendingPathComponent("thumbs", isDirectory: true)
        ensureDirectories()
    }

    public func storeImage(data: Data) -> StoredImageInfo? {
        guard !data.isEmpty else { return nil }
        ensureDirectories()

        let key = Self.cacheKey(for: data)
        let blobURL = blobURL(forKey: key)
        let thumbURL = thumbURL(forKey: key)

        if fileManager.fileExists(atPath: blobURL.path),
           let existingData = try? Data(contentsOf: blobURL),
           let meta = Self.imageMetadata(from: existingData) {
            if !fileManager.fileExists(atPath: thumbURL.path),
               let thumbCG = Self.downsampledCGImage(from: existingData, maxPixelSize: Self.thumbnailMaxPixelSize),
               let thumbPNG = Self.encodePNG(from: thumbCG) {
                try? thumbPNG.write(to: thumbURL, options: .atomic)
                let thumbImage = NSImage(cgImage: thumbCG, size: NSSize(width: thumbCG.width, height: thumbCG.height))
                thumbCache.setObject(thumbImage, forKey: key as NSString)
            } else if thumbCache.object(forKey: key as NSString) == nil,
                      let thumbImage = NSImage(contentsOf: thumbURL) {
                thumbCache.setObject(thumbImage, forKey: key as NSString)
            }

            if fullCache.object(forKey: key as NSString) == nil,
               let fullImage = NSImage(data: existingData) {
                fullCache.setObject(fullImage, forKey: key as NSString)
            }

            return StoredImageInfo(
                blobKey: key,
                thumbKey: key,
                width: meta.width,
                height: meta.height,
                byteCount: existingData.count
            )
        }

        guard let encoded = Self.normalizeToPNG(data: data) else { return nil }
        let pngData = encoded.pngData

        do {
            try pngData.write(to: blobURL, options: .atomic)
        } catch {
            return nil
        }

        if let thumbCG = Self.downsampledCGImage(from: pngData, maxPixelSize: Self.thumbnailMaxPixelSize) {
            if let thumbPNG = Self.encodePNG(from: thumbCG) {
                try? thumbPNG.write(to: thumbURL, options: .atomic)
            }
            let thumbImage = NSImage(cgImage: thumbCG, size: NSSize(width: thumbCG.width, height: thumbCG.height))
            thumbCache.setObject(thumbImage, forKey: key as NSString)
        }

        if let fullImage = NSImage(data: pngData) {
            fullCache.setObject(fullImage, forKey: key as NSString)
        }

        return StoredImageInfo(
            blobKey: key,
            thumbKey: key,
            width: encoded.width,
            height: encoded.height,
            byteCount: pngData.count
        )
    }

    public func storeImage(_ image: NSImage) -> StoredImageInfo? {
        if let tiffData = image.tiffRepresentation, let info = storeImage(data: tiffData) {
            return info
        }
        var proposedRect = CGRect(origin: .zero, size: image.size)
        if let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil),
           let pngData = Self.encodePNG(from: cgImage) {
            return storeImage(data: pngData)
        }
        return nil
    }

    public func thumbnail(for item: ClipboardItem) -> NSImage? {
        let blobKey = item.resolvedBlobKey
        let thumbKey = nonEmpty(item.metadata?.thumbKey) ?? blobKey

        if let thumbKey, Self.isSafeKey(thumbKey) {
            let cacheKey = thumbKey as NSString
            if let cached = thumbCache.object(forKey: cacheKey) {
                return cached
            }

            let thumbFile = thumbURL(forKey: thumbKey)
            if fileManager.fileExists(atPath: thumbFile.path),
               let image = NSImage(contentsOf: thumbFile) {
                thumbCache.setObject(image, forKey: cacheKey)
                return image
            }

            if let blobKey, Self.isSafeKey(blobKey) {
                let blobFile = blobURL(forKey: blobKey)
                if let data = try? Data(contentsOf: blobFile),
                   let thumbCG = Self.downsampledCGImage(from: data, maxPixelSize: Self.thumbnailMaxPixelSize) {
                    let image = NSImage(cgImage: thumbCG, size: NSSize(width: thumbCG.width, height: thumbCG.height))
                    thumbCache.setObject(image, forKey: cacheKey)
                    return image
                }
            }
            return nil
        }

        guard item.kind == .image, !item.content.hasPrefix("blob:"), item.content.count > 16 else {
            return nil
        }
        let legacyKey = "legacy:\(item.id.uuidString)" as NSString
        if let cached = thumbCache.object(forKey: legacyKey) {
            return cached
        }
        guard let data = Data(base64Encoded: item.content, options: .ignoreUnknownCharacters), !data.isEmpty else {
            return nil
        }
        if let thumbCG = Self.downsampledCGImage(from: data, maxPixelSize: Self.thumbnailMaxPixelSize) {
            let image = NSImage(cgImage: thumbCG, size: NSSize(width: thumbCG.width, height: thumbCG.height))
            thumbCache.setObject(image, forKey: legacyKey)
            return image
        }
        if let image = NSImage(data: data) {
            thumbCache.setObject(image, forKey: legacyKey)
            return image
        }
        return nil
    }

    public func fullImage(for item: ClipboardItem) -> NSImage? {
        if let blobKey = item.resolvedBlobKey, Self.isSafeKey(blobKey) {
            let cacheKey = blobKey as NSString
            if let cached = fullCache.object(forKey: cacheKey) {
                return cached
            }
            let blobFile = blobURL(forKey: blobKey)
            if fileManager.fileExists(atPath: blobFile.path),
               let image = NSImage(contentsOf: blobFile) {
                fullCache.setObject(image, forKey: cacheKey)
                return image
            }
            return nil
        }

        guard item.kind == .image, !item.content.hasPrefix("blob:"), item.content.count > 16 else {
            return nil
        }
        let legacyKey = "legacy:\(item.id.uuidString)" as NSString
        if let cached = fullCache.object(forKey: legacyKey) {
            return cached
        }
        guard let data = Data(base64Encoded: item.content, options: .ignoreUnknownCharacters),
              let image = NSImage(data: data) else {
            return nil
        }
        fullCache.setObject(image, forKey: legacyKey)
        return image
    }

    public func appIcon(forBundleID bundleID: String?) -> NSImage? {
        guard let bundleID = nonEmpty(bundleID) else { return nil }
        let cacheKey = bundleID as NSString
        if let cached = appIconCache.object(forKey: cacheKey) {
            return cached
        }
        if missingBundleIDs.contains(bundleID) {
            return nil
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            missingBundleIDs.insert(bundleID)
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        appIconCache.setObject(icon, forKey: cacheKey)
        return icon
    }

    public func fileIcon(forPath path: String) -> NSImage {
        guard !path.isEmpty else {
            return NSWorkspace.shared.icon(for: .data)
        }
        let cacheKey = path as NSString
        if let cached = fileIconCache.object(forKey: cacheKey) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        fileIconCache.setObject(icon, forKey: cacheKey)
        return icon
    }

    public func migrateLegacyBase64IfNeeded(_ item: ClipboardItem) -> (item: ClipboardItem, migrated: Bool) {
        guard item.kind == .image,
              item.metadata?.blobKey == nil,
              !item.content.hasPrefix("blob:"),
              item.content.count > 256,
              let data = Data(base64Encoded: item.content, options: .ignoreUnknownCharacters),
              !data.isEmpty,
              let info = storeImage(data: data) else {
            return (item, false)
        }

        var updated = item
        updated.content = "blob:\(info.blobKey)"
        var metadata = updated.metadata ?? ClipMetadata()
        metadata.blobKey = info.blobKey
        metadata.thumbKey = info.thumbKey
        metadata.imageWidth = info.width
        metadata.imageHeight = info.height
        metadata.byteCount = info.byteCount
        updated.metadata = metadata
        return (updated, true)
    }

    public func removeBlob(key: String?) {
        guard let key = nonEmpty(key), Self.isSafeKey(key) else { return }
        let cacheKey = key as NSString
        thumbCache.removeObject(forKey: cacheKey)
        fullCache.removeObject(forKey: cacheKey)
        try? fileManager.removeItem(at: blobURL(forKey: key))
        try? fileManager.removeItem(at: thumbURL(forKey: key))
    }

    public func removeAllBlobs() {
        thumbCache.removeAllObjects()
        fullCache.removeAllObjects()
        try? fileManager.removeItem(at: blobsDirectory)
        try? fileManager.removeItem(at: thumbsDirectory)
        ensureDirectories()
    }

    public func totalStorageBytes() -> Int64 {
        directoryByteCount(blobsDirectory) + directoryByteCount(thumbsDirectory)
    }

    public nonisolated static func downsampledCGImage(from data: Data, maxPixelSize: Int) -> CGImage? {
        guard maxPixelSize > 0, !data.isEmpty else { return nil }
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    // MARK: - Helpers

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: blobsDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: thumbsDirectory, withIntermediateDirectories: true)
    }

    private func blobURL(forKey key: String) -> URL {
        blobsDirectory.appendingPathComponent("\(key).png", isDirectory: false)
    }

    private func thumbURL(forKey key: String) -> URL {
        thumbsDirectory.appendingPathComponent("\(key).png", isDirectory: false)
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private func directoryByteCount(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: keys),
                  values.isRegularFile == true,
                  let size = values.fileSize else {
                continue
            }
            total += Int64(size)
        }
        return total
    }

    private nonisolated static func isSafeKey(_ key: String) -> Bool {
        guard !key.isEmpty, key.count <= 128 else { return false }
        return key.utf8.allSatisfy { byte in
            (byte >= 48 && byte <= 57) || // 0-9
            (byte >= 65 && byte <= 90) || // A-Z
            (byte >= 97 && byte <= 122) || // a-z
            byte == 45 || byte == 95 // - _
        }
    }

    private nonisolated static func cacheKey(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
        let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(32)
        for byte in digest.prefix(16) {
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0f)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private nonisolated static func imageMetadata(from data: Data) -> (width: Int, height: Int)? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else {
            return nil
        }
        return (width, height)
    }

    private nonisolated static func normalizeToPNG(data: Data) -> (pngData: Data, width: Int, height: Int)? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) {
            if let sourceType = CGImageSourceGetType(source) as String?,
               sourceType == UTType.png.identifier,
               let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
               let width = properties[kCGImagePropertyPixelWidth] as? Int,
               let height = properties[kCGImagePropertyPixelHeight] as? Int,
               width > 0, height > 0 {
                return (data, width, height)
            }

            if let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil),
               let pngData = encodePNG(from: cgImage),
               cgImage.width > 0, cgImage.height > 0 {
                return (pngData, cgImage.width, cgImage.height)
            }
        }

        if let rep = NSBitmapImageRep(data: data),
           let pngData = rep.representation(using: .png, properties: [:]),
           rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return (pngData, rep.pixelsWide, rep.pixelsHigh)
        }

        return nil
    }

    private nonisolated static func encodePNG(from cgImage: CGImage) -> Data? {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutableData as Data
    }
}
