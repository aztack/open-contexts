# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

## Build and validation

The app requires macOS 13+ and Xcode Command Line Tools with Swift 5.9 support. It is a Swift Package Manager project, not a JavaScript app or Xcode project. Run commands from the repository root.

```sh
swift build                              # Debug compilation
swift test                               # All XCTest tests in OpenContextsCoreTests
swift test --filter WindowSearchTests    # One test class
swift test --filter WindowSearchTests/testEmptyQueryPreservesRecentOrder

# Build a runnable, signed .app without an Apple certificate:
SIGNING_MODE=adhoc ./scripts/build-app.sh debug
# Omit debug (or pass release) for release optimization.
dist/OpenContexts.app/Contents/MacOS/OpenContexts --self-check
dist/OpenContexts.app/Contents/MacOS/OpenContexts --ui-self-check
open dist/OpenContexts.app

# Distribution packaging:
APP_ARCH=universal SIGNING_MODE=adhoc ./scripts/build-app.sh release
./scripts/build-dmg.sh

# Release tooling and website regression tests (standard-library dependencies only):
python3 -B scripts/test-release-notes.py
python3 -B scripts/test-check-appcast.py
node scripts/test-website-search.cjs

# Static website preview (also configured in .claude/launch.json):
python3 -m http.server 4173 --directory website
```

There is no configured lint/formatter command. `swift build` compiles the app; `swift test` exercises core policy, not live cross-application behavior.

`build-app.sh` assembles `dist/OpenContexts.app`, embeds Sparkle and the SwiftPM localization resource bundle, generates Info.plist, signs nested components, and runs `--self-check`. Plain `swift build` does not perform this packaging. The script defaults to release/native architecture and Apple Development signing; choose `CODE_SIGN_IDENTITY` when multiple certificates exist. Stable signing and installation paths help preserve Accessibility permission; ad-hoc rebuilds may require granting it again. Supported architectures are native, arm64, x86_64, and universal.

`--self-check` validates shortcuts, settings, and localization. `--ui-self-check` briefly creates/closes panels, requires a logged-in graphical session, and does not request Accessibility permission or install global shortcuts. Live window discovery and global keyboard handling require Accessibility permission. Quit other tools that intercept Command-Tab before manual testing. Additional live diagnostics are dispatched in `Sources/OpenContexts/main.swift` and depend on the current applications/windows.

## Architecture

### App orchestration and platform integration

- `Sources/OpenContexts/main.swift` starts `NSApplication` and retains `AppController` as its delegate. This is an accessory/menu-bar app with no Dock icon or main window, not a SwiftUI `App` lifecycle.
- `AppController.swift` is the main-actor composition root. It owns window discovery, group storage, settings, shortcuts, Sparkle updates, and per-display panels. It translates service/settings changes into panel snapshots and routes panel callbacks and keyboard actions back into services. Panels are recreated when display configuration changes.
- `WindowService.swift` is the cross-application Accessibility adapter. It polls every 0.4 seconds, serializes background AX discovery, skips overlapping scans, and publishes on the main actor. `WindowEligibility` in the core target decides which discovered candidates are switchable. Live identities are based on AX elements; MRU order follows focus. Transient AX failures retain known data where appropriate, while invalid elements are removed.
- Window activation restores minimized windows and coordinates AX main/focused attributes, raising, and application activation. Cross-Space activation has bounded focus-repair retries; subsequent user input or switcher actions cancel repair. The app's own settings windows are registered separately and activated as local NSWindows.
- `WindowSpaces.swift` dynamically loads private SkyLight/AX APIs and probes otherwise-unpublished windows on other Spaces. This is OS-version-sensitive integration with fallbacks, budgets, and cancellation. Unknown Space membership is treated as current. The all-desktops setting expands the switcher, not the sidebar: sidebars remain current-Space-only.

### UI and keyboard state

`Panels.swift` implements the sidebar and switcher as custom nonactivating AppKit panels, including rows, hover, drag/drop, and context menus. Panels receive snapshots and callbacks rather than owning persistence or discovery. `SettingsView.swift` contains both the UserDefaults-backed `AppSettings` and SwiftUI settings views, hosted through `NSHostingController` by `AppController`.

`ShortcutController.swift` owns the session event tap and keyboard state machine and emits `SwitcherAction` values. UI callbacks are deferred until the event tap returns. Ordinary switching commits on modifier release; dedicated search opens without holding a modifier and uses explicit dismissal monitors. Ending a switcher session must reset shortcut state, remove monitors, hide panels, and clear controller session state together. Settings `objectWillChange` handling is deferred one main-loop turn because the notification precedes value storage.

Display policy is in `OpenContextsCore/SwitcherDisplayMode.swift`: primary means `NSScreen.screens.first`, while focused display follows the foreground window and falls back to primary—not the mouse position. See `CONTEXT.md` for the repository's terminology.

### Core policy and persistence

`Sources/OpenContextsCore` holds window models and independently testable policy: group reconciliation/order, eligibility, search/ranking/highlights, Space ordering, display selection, hover state, Dock badge state, and icon retries. `Tests/OpenContextsCoreTests` uses XCTest and imports this target with `@testable`; OS adapters and panels live in the executable target.

`GroupStore.swift` saves groups and restorable window positions to `~/Library/Application Support/OpenContexts/groups.json`. Persisted identity is not the live AX window ID: restoration uses app identity plus document URL or title, with ambiguity handling. `AppController` runs `reconcile` after the first completed scan and then `updateLiveWindows` during ordinary polling; preserve that distinction so scanning does not continuously rewrite history. Group mutations normalize duplicates, preserve pins/order, save atomically, and publish `revision`. Corrupt input blocks writes to avoid overwriting the existing file. Groups organize windows; they do not reopen applications or restore window geometry.

`WindowSearch.swift` performs case/diacritic-insensitive contiguous token matching against app names and titles, ranks results, and supplies highlight ranges. Chinese text supports full toneless pinyin, not initials. Keyboard query input is currently printable ASCII only.

### Localization

`Localization.swift` resolves the selected language and reads `Resources/{en,es,fr,ja,zh}.lproj/Localizable.strings`. It supports both SwiftPM execution and the resource bundle embedded in the packaged app. All five string tables must have identical key sets and nonempty values; `--self-check` enforces this.

## Design constraints

`docs/adr/0001-native-macos-ui.md` establishes AppKit for panels, SwiftUI for settings, and system APIs for cross-app control. The UI acceptance target is fidelity to Contexts 3.9.0, not a redesign to a newer macOS visual style.

`docs/adr/0002-window-granularity.md` establishes individual windows as the unit of grouping, pinning, and drag ordering. Windows from one app can belong to different groups; apps without windows do not get sidebar entries. Cross-restart restoration is best-effort, not guaranteed identity recovery. Custom empty groups remain visible.

## Website and releases

`website/` is directly served static HTML/CSS/JavaScript, with English and Chinese pages and shared interactive app mockups in `website/assets/site.js`. There is no frontend package manifest or build step. `scripts/test-website-search.cjs` evaluates the mock implementation and checks search, grouping, and display behavior. `.github/workflows/deploy-website.yml` deploys this directory directly to Cloudflare Pages when website changes land on main.

`VERSION` supplies the stable app version; `CHANGELOG.md` supplies release notes. Pushing a `v*` tag triggers `.github/workflows/release.yml`: metadata/tooling checks, Swift tests, universal app/DMG packaging, signing/notarization according to mode, and signed Sparkle appcast generation before publication. Sparkle is pinned in `Package.swift`; its public key comes from `config/sparkle-public-key.txt`, and the build script embeds the fixed latest-release appcast URL. Release signing requirements and secrets are documented in README.md.
