# ShotLink 🔗

A fast, native macOS menu bar app: **screenshot → annotate → share as a link**.

Built entirely in Swift on ScreenCaptureKit, AppKit and Network.framework. No Electron, no browser dependencies, no third-party packages.

## Features

- **Menu bar app** (`LSUIElement`) — always one click away, no Dock icon.
- **Three capture modes**
  - **Region** — full-screen overlay with crosshair, drag to select, live size readout, Esc to cancel. Works across multiple displays.
  - **Window** — hover any on-screen window to highlight it (app + title shown), click to capture it cleanly with proper window selection. Includes the window's real content, not a rect crop.
  - **Full Screen** — captures the display under your cursor.
- **Annotation editor**
  - Arrows (filled heads, Shift = 45° snapping), boxes (Shift = square), text (click and type, Enter to commit)
  - Colors, stroke widths (2/3/5/8 pt), text sizes (16–48)
  - Undo (⌘Z), clear, copy image (⌘C), save PNG (⌘S)
  - Retina-correct export: annotations are stored in point space and re-rendered at full pixel resolution
- **Share as link**
  - **Local network server** (default): built-in HTTP server, links like `http://192.168.x.x:8787/ab12cd` work instantly for anyone on your LAN. HTML viewer page + raw PNG + index + `/healthz`.
  - **Custom endpoint**: POST the PNG (multipart, field `file`, optional bearer token) to your own server; accepts `{"url": …}` or a plain-text URL back. Works internet-wide.
  - Link is **copied to your clipboard** automatically, with a system notification.
- **Recent shots** in the menu — click to re-copy a link. History persisted across launches (last 100).
- **Global hotkeys** (Carbon, no Accessibility permission needed):
  | Hotkey | Action |
  | ------ | ------ |
  | ⌃⇧2 | Capture region |
  | ⌃⇧3 | Capture window |
  | ⌃⇧4 | Capture full screen |
  | ⌘⏎ (editor) | Share link |
  | Esc | Cancel capture |

## Requirements

- macOS 14.0+ (uses `SCScreenshotManager`)
- Screen Recording permission (the app will prompt and deep-link to System Settings on first launch)

## Build & run

```sh
make run        # builds universal release binary, bundles + ad-hoc signs ShotLink.app, opens it
make bundle     # just build .build/ShotLink.app
make install    # copy to /Applications
make clean
```

No Xcode required — only the Swift toolchain (Xcode or Command Line Tools).

## Custom endpoint contract

```
POST <your endpoint>
Content-Type: multipart/form-data; boundary=…
Authorization: Bearer <token>        # optional

file=<PNG bytes>
```

Response: `200` with `{"url": "https://…"}` (also accepts `link`, `href`, or nested `data.url`), or the bare URL as plain text. The URL is copied to the clipboard and stored in history.

Any simple upload service works — e.g. a 10-line nginx/Express/Cloudflare Worker endpoint.

## Architecture

```
Sources/ShotLink/
├── main.swift                     # NSApplication bootstrap (accessory policy)
├── App/
│   ├── AppDelegate.swift          # wiring, share pipeline, recents cache
│   ├── StatusBarController.swift  # NSStatusItem + dynamic menu
│   ├── HotKeyManager.swift        # Carbon global hotkeys
│   └── Notify.swift               # UNUserNotificationCenter + sound
├── Capture/
│   ├── CaptureManager.swift       # SCScreenshotManager grabs (region/window/full)
│   ├── OverlayWindow.swift        # borderless all-screen overlay + drawing helpers
│   ├── RegionSelectionController.swift
│   └── WindowSelectionController.swift
├── Editor/
│   ├── Annotation.swift           # model + arrow/box/text drawing
│   ├── AnnotationCanvasView.swift # interactive canvas + PNG flattening
│   └── EditorWindowController.swift
├── Share/
│   ├── ShotStore.swift            # actor: PNG files + history.json
│   ├── LocalShareServer.swift     # NWListener HTTP server + LAN IP detection
│   └── Uploader.swift             # custom endpoint multipart upload
└── Settings/
    ├── Settings.swift             # UserDefaults
    └── PreferencesWindowController.swift
```

### Performance notes

- Still captures use `SCScreenshotManager.captureImage` (single-shot, no persistent stream running in the background — zero idle CPU/GPU cost).
- Overlays are plain `NSView` drawing with Core Graphics paths; annotations re-render at export resolution rather than being rasterized at screen scale.
- The share server is event-driven on `NWListener`; requests are handled off the main thread, and image bytes are read straight from disk per request.
- Shot IDs are 6-char unambiguous base-32; files live in `~/Library/Application Support/ShotLink/shots/`.

## Privacy

Screenshots never leave your Mac except when you explicitly share (LAN server or your configured endpoint). The local server binds all interfaces but only serves 6-char shot IDs — no directory traversal, no other files.
