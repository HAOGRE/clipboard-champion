# Clipboard manager research

Research completed on 2026-12-26. The implementation combines the most durable interaction patterns while keeping the product focused.

| Product | What users value | What we adopted |
| --- | --- | --- |
| Alfred Clipboard History | Fast keyboard access from a launcher | A dedicated global ⌘⇧V shortcut and keyboard-first window |
| Raycast Clipboard History | Search, paste-as, encryption/local privacy, OCR and natural-language actions | Search, source metadata, local-only storage, on-device OCR, explicit privacy settings |
| Paste | Visual history, filters, pinboards and previews | Type/date filters, pinned/favorite clips, large detail preview |
| Maccy | Native, lightweight, open-source and single-purpose | Native AppKit/SwiftUI app with no account or network layer |
| Clipy | Snippets, image thumbnails, OCR and privacy exclusions | OCR, thumbnails, app exclusion list, secret suppression |
| CopyQ | Editing, tags, tabs and extensible history | Notes, import/export and duplicate collapse in the first release |
| Apple AppKit | NSPasteboard.changeCount is the ownership-change primitive | Poll changeCount, then read only the changed payload |

## Product subtraction

Features intentionally left out of the first release are cloud sync, multi-device collaboration, account systems, AI chat, a general launcher, and a plugin marketplace. Each would increase permissions, latency, data exposure, or cognitive load before the core recover-and-reuse loop is perfect.

## Sources

- Apple Developer, https://developer.apple.com/documentation/appkit/nspasteboard/changecount
- Raycast, https://www.raycast.com/core-features/clipboard-history
- Raycast manual, https://manual.raycast.com/clipboard-history
- Maccy, https://maccy.app/
- Clipy, https://clipy-app.com/
- Clipy GitHub, https://github.com/Clipy/Clipy
- Paste, https://pasteapp.io/help/paste-on-mac
- PasteNow, https://pastenow.app/
- CopyQ, https://hluk.github.io/CopyQ/

## UI library and design-system decisions

- Apple Human Interface Guidelines informed the menu-bar utility window and compact panel behavior.
- SwiftUI remains the primary UI layer because the product is a native macOS utility. The design uses system typography, SF Symbols, materials, hover states and Liquid Glass when available on newer macOS releases.
- SwiftUIX was evaluated as a broad component expansion. It was not added because the critical interaction can stay within native SwiftUI, which keeps startup time, binary size and visual consistency tighter.
- Sindre Sorhus's KeyboardShortcuts was evaluated for its Recorder component and conflict handling. The current release keeps the small Carbon bridge for the global trigger while the settings surface offers safe presets. A future release can adopt the Recorder when arbitrary shortcut recording becomes a core requirement.
- Raycast's detail pane and Alfred's position shortcuts informed the two-pane preview and ⌘1–⌘9 paste affordances. The launch surface remains intentionally compact.
