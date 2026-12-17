<img src="docs/images/icon.png" width="112" alt="WireShadows app icon">

# WireShadows

**1.8.1 build 19** · [Round 13 comparison and tests](.ai-learning/CRUCIBLE_2026-12-17_R13.md). Certification remains blocked. Existing downloads are unchanged.

A native Mac news reader and research workstation. Read an attributed excerpt, compare the reporting behind it, and follow what changes over time.

**Apple Silicon only · macOS 14 or later · SwiftUI and AppKit · Local SQLite · [MIT](LICENSE)**

No subscription, account, analytics or mandatory API key. News comes directly from enabled sources. Agent connections, World Monitor and the local HTTP bridge start off.

![The Today list and article reader with an attributed excerpt, reading controls, timeline and research tools](docs/images/reader.png)

**Version 1.8.1 (build 17)** · [Changes and upgrade notes](CHANGELOG.md) · [Validation](docs/VALIDATION.md) · [Crucible R2 report](.ai-learning/CRUCIBLE_2026-12-16_R2.md)

## What's new in 1.8.1

Crucible Round 2 maintenance release: read-only library queries no longer acquire write locks or fail during damaged-library write-stop, stale `N` next-unread lookups cancel cleanly on navigation, damaged snapshot restores surface recovery advice, oversized non-2xx HTTP error responses preserve status and `Retry-After`, bulk Redo (`⇧⌘Z`) is 2.27× faster at 50k stories, OPML import enforces DTD/entity refusal, and VoiceOver decorative symbols and sort/status labels are cleaned up. See the [full list of changes](CHANGELOG.md).

## Start reading

New to WireShadows? Click **Start Reading** on first launch and Today starts checking enabled sources when automatic refresh is on. If you have a WireShadows or Agent News Bot backup, choose **Import Backup…** instead. WireShadows uses its own library and never imports in place. See [moving your research](docs/APPLICATION_RECOVERY.md).

### First launch

[Download the latest release](https://github.com/ShadowfetchStudio/WireShadows/releases/latest). It requires an Apple Silicon Mac with macOS 14 or later.

1. Download `WireShadows-1.8.1-macos-arm64-identity.zip` and `SHA256SUMS`. In the download folder, run `shasum -a 256 -c --ignore-missing SHA256SUMS` and check that the ZIP reports `OK`.
2. Double-click the ZIP. It expands to a `WireShadows-1.8.1-macos-arm64-identity` folder with the app, `READ-ME-FIRST.md` and the license. Move `WireShadows.app` to Applications. To upgrade, quit WireShadows first. Your library stays where it is.
3. Open WireShadows.

The 1.8.1 build is signed for development with an Apple Development certificate (team MJ53Q33F9P) and the hardened runtime. It is **not notarized** by Apple, so Gatekeeper may block it on other Macs. If macOS says it can't verify the app, Control-click `WireShadows.app` in Applications, choose **Open**, then click **Open** again. If macOS still refuses, which newer versions do, click **Done**, open **System Settings → Privacy & Security**, click **Open Anyway** beside the WireShadows message and confirm. You only need to do this once. The [Mac installation guide](docs/MAC_INSTALL.md) shows how to check the signature and architecture. You can also build from trusted source.

### Build from source

From a source checkout with a native Apple Silicon Xcode toolchain and Python 3, run

```sh
./build.sh --arch arm64
open build/WireShadows.app
```

The local build is ad-hoc signed. It stays under `build/` unless you explicitly install it.

To build, sign and install in one step, run `scripts/install.sh`. It signs with a matching Apple Development identity for team MJ53Q33F9P when available (otherwise ad hoc), verifies the signature, and replaces `/Applications/WireShadows.app` in place so the Dock icon keeps working. It refuses to replace a running copy unless you pass `--force`, and it never touches your library. Set `INSTALL_DIR` to install somewhere else. Reading, searching and editing work without Python. The backup and maintenance helpers require Python 3.10+ with SQLite. See [installation and verification](docs/MAC_INSTALL.md) and [validation notes](docs/VALIDATION.md).

Press **⌘/** or choose **Help → WireShadows Help** to search the offline guide. Help is also available before you create a library.

1. Choose your desks and click **Start Reading**. With **Get stories now** on, WireShadows checks your sources at once and shows its progress, so you land on a full Today list. New libraries start with 11 general desks; add Markets, Polymarket or Weather in **Settings → Desks**. Turn the switch off to start offline and press **⌘R** when you want a refresh.
2. Pick a headline in **Today** or a desk. **Story** shows the publisher, excerpt and original link. **Reports** compares grouped coverage. **Timeline** shows what changed and when.
3. **Save** (⌘S) adds the existing research bookmark. **Follow** tracks revisions. A read mark, a seen update, an editorial approval and an agent acknowledgement are separate actions.
4. Press **⌘F** and type in the toolbar search field to explore retained stories by text, publisher, desk, date, read state or bookmark. The search stays on your Mac. **Research Library** adds saved queries, alerts, review status, notes and draft tools.
5. To make a local reading list, filter the page and open **Reading Digest**. Review the stories and publisher links, then copy or save the text. Excerpts are optional. Your notes and drafts stay private.

![Dark mode with two source accounts of the same story side by side](docs/images/comparison.png)

Both images show native reader panes with the sidebar hidden and synthetic reports. A second link may repeat the same wire report. Open the originals to evaluate the evidence.

## Make reading comfortable

Click **Reading Options** in the toolbar to switch between Serif and System, adjust the text from 13 to 24 pt, or hide list excerpts with **Compact List**. These choices stay on this Mac. The size reset returns to 17 pt. The toolbar keeps Share and the story menu available across all three tabs.

In **Research Library**, expand **Save Filters and Watch for Changes** to name a search or set up alerts. See the [design review and test notes](docs/READER_DESIGN.md).

## Choose your coverage

The 14 desks are Breaking, Politics, World, Business, Markets, Tech, AI, Science, Health, Entertainment, Sports, Hacker News, Polymarket and Weather.

**Sources** lists 52 built-in RSS feeds and four data connectors. Enable or pause individual sources, inspect recent errors and retries, or preview a public HTTPS RSS or Atom feed. A source mute changes visibility. Disabling a source stops future checks. Prior research remains available.

Moving from another reader? Choose **Sources → Feed Lists → Import OPML**. Review names and addresses, assign desks and add the feeds paused. **Export Custom Feeds** writes a local OPML list.

**Today** shows the latest committed feed. Offline and partial refreshes can carry earlier stories forward. Check the freshness label or **Operations** for gaps. **Saved**, **Following** and **Search** use the durable journal. WireShadows retains attributed excerpts and links. Full articles open at the publisher.

**Settings → Alerts** can show local notifications for new saved search matches and followed story updates. They start off and contain only counts. Quiet hours default to 10 pm through 7 am local time.

**Settings → General** can add five headlines to the menu bar. They come from Today in your preferred list order, with enabled desks and publisher mutes applied. Selecting one opens Today and clears its filters.

## Keyboard

| Action | Shortcut |
| --- | --- |
| Next story · Previous story | J · K |
| Next unread story, wrapping to the top of the view | N |
| Toggle read · Save or remove · Open original | M · S · O |
| Page down · Page up in the story | Space · ⇧Space |
| Refresh · Search | ⌘R · ⌘F |
| Today · Following · Saved · Search | ⌘1 · ⌘2 · ⌘3 · ⌘4 |
| Review Followed Updates · Mark Update Seen | ⇧⌘2 · ⇧⌘M |
| First five desks in the sidebar | ⌘5 … ⌘9 |
| Save story · Open original | ⌘S · ⌘O |
| Toggle read · Toggle follow | ⇧⌘U · ⇧⌘L |
| Mark All as Read · Mark Older Than This as Read | ⌘K · ⌥⌘K |
| Undo or redo a bulk read change | ⌘Z · ⇧⌘Z |
| Bigger · Smaller · Actual size text | ⌘+ · ⌘− · ⌘0 |
| Show or hide the inspector | ⌃⌘I |
| Reading Digest | ⇧⌘D |
| Research Library · Edit Story and Drafts | ⌘L · ⇧⌘E |
| Copy X draft · Review Hermes handoff when enabled | ⇧⌘C · ⇧⌘H |
| Settings · Reopen the reader | ⌘, · ⌘N |

J, K and N cross page boundaries. Single-letter shortcuts never fire while you type in the search field, a form or a sheet. In the story editor, ⌘S saves changes to the current draft and notes.

**Mark All as Read** (⌘K, the check mark above the list or the story menu) marks every unread story in the current section and filters, on every page. **Mark Older Than This as Read** (⌥⌘K) marks the selected story and every story below it. Neither asks for confirmation: a banner shows how many changed, and **Undo** there or ⌘Z restores exactly the earlier read marks. A revision that arrives after the list loaded stays unread.

New libraries mark a story read 750 ms after you select it. Existing libraries keep their setting in **Settings → Reading**. With the **Unread** filter on, the story you are reading stays in the list until you move to another one.

Control-click a story and choose **Find Stories from This Publisher** to start a new search across retained coverage. This replaces the current search. The source filter matches part of a publisher name, including contributing reports. **Clear** beside the filter summary keeps your text, scope and quick filters. If nothing matches, **Keep Only Text** searches the retained library again with default filters.

Press **⇧⌘2** to review all followed updates. This clears any existing Following filters. Each story opens on its timeline. **Mark Seen** (⇧⌘M) acknowledges updates through the displayed revision and moves to the next available story in the filtered list. Reading, bookmarking and saved-search alerts keep their separate states. Press **⌘2** to leave update review.

Open **Timeline** to see the newest retained change expanded. Compare earlier and updated excerpts there. A gap means the previous revision is unavailable.

## Work with a story

- [Reader and library](docs/RESEARCH_LIBRARY.md) · [Story identity](docs/STORY_MODEL.md) · [Group repairs](docs/GROUP_REPAIRS.md)
- [Saved-search alerts](docs/SAVED_SEARCH_ALERTS.md) · [Editorial briefs](docs/EDITORIAL_BRIEFS.md) · [Platform approvals](docs/PLATFORM_APPROVAL.md)
- [Source checks](docs/SOURCE_HEALTH.md) · [Refresh and snapshots](docs/SNAPSHOT_AND_REFRESH.md) · [Operations and storage](docs/OPERATIONS.md)
- [Application migration](docs/APPLICATION_RECOVERY.md) · [Research backups](docs/RESEARCH_RECOVERY.md) · [Retention](docs/HISTORY_RETENTION.md)
- [Privacy](PRIVACY.md) · [Sources and rights](docs/DATA_RIGHTS.md) · [Dependencies](docs/DEPENDENCIES.md)

## Optional integrations

**Settings → Advanced** controls Hermes, OpenClaw, World Monitor and the authenticated IPv4 loopback API. Direct handoffs show the exact message before sending. Enabling the bridge lets authorized local clients read research and perform documented writes. Keep its token private.

[Agent handoffs](docs/AGENT_HANDOFF.md) · [API v1](docs/API_CONTRACT.md) · [Reliable consumers](docs/CONSUMER_RECOVERY.md) · [Agent descriptor](skills/wireshadows/SKILL.md) · [World Monitor](docs/worldmonitor.md)

## Development

WireShadows 1.8.1 continues the history of Agent News Bot 1.4.0, which it replaces. The supported product is the native ARM64 Mac app. The former Linux service and installer have been retired. A test-only compatibility harness in [tests/reference](tests/reference/README.md) exercises historical data and v1 compatibility. It is excluded from the app. Older product documents are preserved in [history](docs/history/README.md).

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changes](CHANGELOG.md) · [License](LICENSE)

## Continuous quality review

[Testing history and next experiments](.ai-learning/LEARNING_LOOP.md) · [Round 12 findings](.ai-learning/CRUCIBLE_2026-12-17_R12.md). Run `python3 -B .ai-learning/loop.py` to review open risks before contributing.
