# Clipboard Champion

Clipboard Champion is a focused, native macOS clipboard manager built from first principles.

## Product principle

The only job is to make copied content recoverable in the shortest possible path. The app records clipboard changes locally, makes them searchable immediately, previews the original content, and puts it back into the system clipboard or the active app.

The first release deliberately excludes accounts, cloud sync, team boards, AI chat, and a general-purpose launcher. The activation surface is a compact retrieval panel. The surface area stays small so the core loop remains fast and trustworthy.

## Delivered in this repository

- Native SwiftUI/AppKit macOS app, macOS 14+
- Menu bar resident app with a configurable global shortcut
- Alfred-style `⌘1`…`⌘9` item shortcuts, Return to paste, Escape to dismiss
- Automatic text, links, images and file URL history
- Full-text search across content, source app, notes and on-device OCR
- Pinned, favorite, today and type filters
- Alfred-style quick panel with ⌘1–⌘9 position shortcuts, Return to paste, Escape to dismiss
- Rich preview with image thumbnails, OCR text and color swatches
- Native materials, hover states and Liquid Glass on supported macOS releases
- One-click copy and paste simulation, with file reveal
- Duplicate collapsing and configurable retention up to 10,000 clips
- Sensitive-content classification with secret suppression enabled by default
- Local JSON persistence, import and export
- Pause monitoring and delete-all / delete-unpinned controls
- Unit tests for classification and fingerprint invariants

## Build and run

    ./build_app.sh
    open "dist/Clipboard Champion.app"

The executable can also be run directly during development.

    swift build
    .build/arm64-apple-macosx/debug/ClipboardChampion

The app stores its data at ~/Library/Application Support/ClipboardChampion/. No network request is made by the app. Pasting into another application may require Accessibility permission in System Settings because macOS protects synthetic keyboard events.

## Design decisions

- NSPasteboard.changeCount is polled instead of repeatedly reading clipboard payloads. This is the smallest reliable observation primitive exposed by AppKit.
- All user data stays local and is encoded as a recoverable JSON file. Export is explicit.
- Images are stored as TIFF data and OCR runs on-device through Vision.
- Likely API keys, private keys and password-like values are ignored by default. Users can turn this off in Settings.
