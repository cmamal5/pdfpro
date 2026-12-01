# PDFPro: a native macOS PDF editor (SaaS-ready)

A native SwiftUI + PDFKit PDF editor for macOS 14+. It has a free tier, a Pro subscription
gated by license keys (Lemon Squeezy by default), and a 7-day trial.

## Run it

You only need the Xcode **Command Line Tools**. A full Xcode install isn't required.

```bash
swift run                         # quick dev loop (bare executable)
./scripts/build_app.sh debug      # dist/PDFPro.app (debug: Settings ▸ License ▸ "Force Pro")
./scripts/build_app.sh            # release, universal, ad-hoc signed
./scripts/check.sh                # headless tests for the PDF engine
open dist/PDFPro.app
```

To open it in Xcode later, run `open Package.swift`.

## Features

| Free | Pro |
|---|---|
| Open, view, search, outline, thumbnails | Freehand drawing, shapes, arrows, lines |
| Highlight, underline, strikethrough, notes | Text boxes |
| Rotate pages, print, save, fill forms | E-signatures (drawn or typed, saved as vector ink) |
| | Permanent redaction (affected pages are rasterized, so the text is really gone) |
| | Reorder pages by dragging, delete, insert, duplicate, extract |
| | Merge (reorderable list) and split (every N pages / custom ranges) |
| | OCR: Vision adds an invisible, selectable, searchable text layer |
| | AES password protection with print/copy/edit permissions |
| | Compression (balanced, or strong re-render that stays searchable) |
| | Watermarks, page numbers, Bates numbering |
| | Export pages as PNG/JPEG, extract text (OCR fallback) |
| | Images → PDF, flatten annotations |

Editor details: snapshot-based undo/redo (40 levels), selecting/moving/deleting annotations,
a per-tool color/width inspector, single-key tool shortcuts (V H U K N T D R O L A X G),
⇧ to constrain shapes, drag-and-drop to open, recent files, one window per document,
and a save prompt on window close and on quit.

## Architecture

```
Sources/PDFPro/
  App/          PDFProApp (scenes, app delegate), AppCommands (menus & shortcuts)
  Editor/       EditorState (per-window model: document, tools, undo, all commands)
                AnnotatingPDFView (PDFView subclass: mouse → annotations)
                AnnotationFactory, EditorTool, PDFKitView (SwiftUI bridge)
  Services/     Pure PDF engine, no UI. Covered by Tests/ServiceChecks
                PageOperations, PDFRenderer (CGPDF re-render + overlay), StampService,
                DocumentServices (security, OCR, compression, redaction, flatten)
  Licensing/    ProFeature (what's gated), LicenseManager, LicenseBackend, Keychain,
                PaywallView, AppConfig (your store settings)
  Signatures/   Signature model/store + drawing/typing sheet
  Views/        ContentView, toolbar, sidebar, inspector, welcome, sheets, settings
```

* **Gating:** call `editor.requirePro(.feature)`. It returns `false` and shows the paywall
  if the user isn't entitled. To change what's free, edit `EditorTool.proFeature` and the
  `requirePro` call sites.
* **Heavy jobs** (OCR, compression, flatten) run in detached tasks on serialized `Data`,
  so the live `PDFDocument` is never shared across threads.
* **Swapping license providers:** implement `LicenseBackend` (Paddle, Keygen, or your own
  API) and pass it to `LicenseManager(backend:)`.

## Turning it into a business: remaining steps

1. **Store setup.** Create a Lemon Squeezy product with license keys enabled and
   activation limit = devices per seat. Fill in `Licensing/AppConfig.swift`: checkout URL,
   portal URL, store ID and product ID. The store/product check stops keys from other
   stores being accepted.
2. **Signing and notarization.** You need an Apple Developer account ($99/yr).
   ```bash
   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build_app.sh
   ditto -c -k --keepParent dist/PDFPro.app dist/PDFPro.zip
   xcrun notarytool submit dist/PDFPro.zip --keychain-profile notary --wait
   xcrun stapler staple dist/PDFPro.app
   ```
   Then ship a DMG (e.g. `create-dmg`).
3. **Auto-updates.** Add [Sparkle](https://sparkle-project.org) as an SPM dependency and
   host an appcast.
4. **App icon.** Put `Resources/AppIcon.icns` in place. The build script picks it up.
5. **Crash reporting and analytics.** For example Sentry, TelemetryDeck or PostHog.
   Count paywall views per `ProFeature` to learn what sells.
6. **Hardening (optional).** Validation runs client-side against the provider's API,
   which is the norm for indie Mac apps. For stronger protection, put a small server in
   front that returns signed entitlement tokens, and verify the signature in the app.
7. **Mac App Store alternative.** Implement `LicenseBackend` with StoreKit 2
   subscriptions. Apple takes 15–30% but handles billing. You'd also need sandboxing and
   an Xcode project.

## Known limitations / roadmap ideas

* No in-place editing of existing page text. You can add text boxes or white-out and
  retype. True content-stream editing needs a lower-level PDF library (e.g. PDFium/MuPDF).
* Form *creation* (adding new fields), PDF/A export, Office export, document compare,
  cloud sync and team sharing aren't built yet. These are the natural next Pro/Team-tier
  features.
* Undo snapshots the whole document, which is simple and robust but memory-heavy for very
  large files.
* PDFKit's built-in `saveTextFromOCR` write option doesn't produce a text layer on current
  macOS, so OCR uses Vision plus our own invisible-text overlay
  (`OCRService.addTextLayer`).
