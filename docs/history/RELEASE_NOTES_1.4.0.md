# Agent News Bot 1.4.0 — Apple-Native macOS Newsroom, Speed & Workflow

- **Target platform:** macOS 14+ on Apple Silicon (`arm64`)
- **Verified hardware:** Apple Silicon Mac, macOS 27.2.1 (`arm64`), Swift 6.4

## Highlights

### Apple-Native macOS Interface & Workflow
- **Adaptive System, Light & Dark Appearance (`Theme.swift`, `SettingsStore.swift`, `App.swift`):** Replaced the forced dark-only blue-slate theme with authentic macOS Human Interface Guidelines dynamic colors (`#F5F5F7` / `#FFFFFF` / `#007AFF` in Light, `#1C1C1E` / `#232326` / `#0A84FF` in Dark) and a live segmented Appearance selector (`System`, `Light`, `Dark`) in Settings.
- **Non-Blocking Live Refresh (`ContentView.swift`):** Stories remain visible and readable during manual and automatic refreshes behind a subtle inline progress banner instead of replacing the article list with a blank spinner.
- **Editorial Readability & Actions:** Refined 3-column News/Mail layout with 2-line story summaries in list rows, `⌘F` instant search focus with clear button, `⌘O` Open in Browser, comfortable `680pt` reading column width, consolidated primary action bar + Send menu, and an X Draft card with color-coded `X / 280` pill and inline Copy button.
- **Tabbed macOS Settings (`SettingsView.swift`):** Reorganized the 10-section scrolling form into 5 native macOS settings tabs (`General`, `Desks`, `Agents & Bridge`, `World Monitor`, `Credentials`) while preserving all explicit Keychain credential-safety controls.

### Speed & Concurrency
- **O(1) Sidebar & Cached Filter (`Engine.swift`):** Precomputed `deskCounts: [Desk: Int]` and cached `filtered: [Article]` eliminate 14+ redundant full-array filter passes and lowercased allocations on every SwiftUI redraw.
- **Parallel Fetch & Agent Probing (`Engine.swift`):** `refreshAgents()` now probes Hermes and OpenClaw concurrently (`async let`), and `fetchFresh()` runs agent probing and World Monitor digest fetching concurrently alongside all 14 desk fetches instead of sequentially.
- **Batched SQLite Ledger (`Freshness.swift`):** Added `PRAGMA synchronous=NORMAL` (safe with WAL) and `markBatch(...)` using a single `BEGIN IMMEDIATE ... COMMIT` prepared-statement transaction instead of per-article autocommit transactions.

## Component Coverage Matrix

| Component | Review | Improvements | Verification |
|---|---|---|---|
| `Sources/Theme.swift`, `Sources/App.swift` | Reviewed | Dynamic Light/Dark/System `NSColor` palette, `AppearanceMode`, `⌘O` shortcut | `tests/test_macos_v130.py`, `tests/test_macos_v140.py`, `swiftc` arm64 build |
| `Sources/ContentView.swift` | Reviewed | Non-blocking refresh banner, `deskCounts` O(1) sidebar, `⌘F` search, editorial inspector, inline X Draft copy | `tests/test_macos_v140.py`, live app launch & UI verification |
| `Sources/SettingsView.swift`, `Sources/SettingsStore.swift` | Reviewed | Native 5-tab macOS Settings, Appearance persistence, preserved Keychain safety | `tests/test_macos_v140.py`, `swiftc` arm64 build |
| `Sources/Engine.swift`, `Sources/Freshness.swift` | Reviewed | Cached `filtered` + `deskCounts`, concurrent `async let` probes & World Monitor, batched `markBatch` SQLite | `tests/test_macos_v140.py`, full 444-test suite |
| `Sources/APIContract.swift`, `build.sh`, `skills/agent-news-bot/SKILL.md` | Reviewed | Version parity `1.4.0` (build `4`), Apple Development signing & verification | `tests/test_macos_v130.py`, `codesign --verify --deep --strict` |
