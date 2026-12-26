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
