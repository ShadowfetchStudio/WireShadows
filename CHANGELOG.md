# Changes

## Unreleased

Search entries changed by another writer are now rebuilt in short committed slices. A search interrupted by the next keystroke keeps the finished work, and another process can save between slices instead of waiting for the whole rebuild. [Round 12 results and open checks](.ai-learning/CRUCIBLE_2026-12-17_R12.md).

An open library now refreshes affected search entries when another writer changes a story. The reader no longer needs to quit and reopen to see the correction. [Round 11 results and open checks](.ai-learning/CRUCIBLE_2026-12-17_R11.md).

Upgrading a library from build 15 or earlier now rebuilds every search entry once, so stories changed before the update can be found by their current text. [Round 10 results and open checks](.ai-learning/CRUCIBLE_2026-12-17_R10.md).

On reopening a reader library, search now reindexes stories changed by another local writer, even when the timestamp stayed the same. [Round 9 results and open checks](.ai-learning/CRUCIBLE_2026-12-17_R9.md).

The first reader index now rejects a story whose stored key differs from its payload ID, including stories outside the selected filter. [Round 8 results and open checks](.ai-learning/CRUCIBLE_2026-12-17_R8.md).

Build 14 restores missing search entries from local evidence when a library reopens. [Round 7 results and open checks](.ai-learning/CRUCIBLE_2026-12-17_R7.md).

Forced writer exits on either side of a commit preserved the expected note, bookmark and version. Reader tests now scale to 30,000 stories. [Round 6 results and open checks](.ai-learning/CRUCIBLE_2026-12-17_R6.md).

Repeated reader tests covered paging, search, save and undo on 10,000 generated articles. [Round 5 results and open checks](.ai-learning/CRUCIBLE_2026-12-16_R5.md).

Added a [continuous review](.ai-learning/LEARNING_LOOP.md) with measured baselines, five prioritized experiments and automated checks for missing evidence and stale updates.

The menu bar now announces WireShadows instead of Radio. Local ad hoc builds enable hardened runtime. Incomplete staged apps are rejected before replacement. [Verification](.ai-learning/CRUCIBLE_2026-12-16_R4.md).

### WireShadows for Mac · 1.8.1 build 13

Build scripts now stage the complete Mac app before replacing the previous output in one filesystem operation. A mismatched bundle identifier stops replacement. See the [Crucible review](.ai-learning/CRUCIBLE_2026-12-16_R4.md).

## WireShadows 1.8.1 (2026-12-16)

Build 11. Crucible Round 2 reliability, performance, security and accessibility improvements. Signed for development (Apple Development, team MJ53Q33F9P) with the hardened runtime; not notarized (see [Mac installation](docs/MAC_INSTALL.md)). See the [Crucible Round 2 report](.ai-learning/CRUCIBLE_2026-12-16_R2.md) for verification details and remaining open gates.

- Read-only database queries (`alerts`, `repairReceipt`, `reconcileGroups`, `researchContext`, and `SourceHealth.list`) no longer take write locks or fail under damaged-library write-stop, so intact tables remain readable during recovery.
- Navigating away while searching for the next unread story (`N`) now cancels the in-flight lookup so stale results or toasts never clobber the new view.
- Launching with a damaged library snapshot now names the damaged library and points to Help → Backups instead of showing a generic restore error.
- Oversized non-2xx HTTP error responses in the feed transport stop buffering immediately while preserving the HTTP status code and `Retry-After` backoff header, and redirect bodies are discarded while following redirects.
- Bulk Redo (`⇧⌘Z`) batches its SQLite lookup with `json_each` instead of an N+1 query loop, making a 50,000-story redo 2.27× faster (`499 ms → 220 ms`). Ingest payload preparation is also hoisted outside the exclusive write lock.
- OPML import (`OutlineReader`) now enforces XML parser DTD and entity refusal callbacks matching the RSS parser.
- Decorative SF Symbols in warning banners, footer status, and evidence cards are hidden from VoiceOver, and the Sort menu and footer status button now include explicit accessibility labels and hints.
- No data migration or new dependency.

## WireShadows 1.8.0 (2026-12-16)

Build 10. This is the first release published since 1.5.0. It also contains the 1.6.0, 1.6.1, 1.7.0 and 1.7.1 local candidates listed below, which were never published, so read those sections too if you are upgrading from 1.5.0. The app is signed for development (Apple Development, team MJ53Q33F9P) with the hardened runtime. It is not notarized, so macOS may block the first launch of a downloaded copy; see [Mac installation](docs/MAC_INSTALL.md). The [Crucible report](.ai-learning/CRUCIBLE_2026-12-16.md) records how this build was tested and what is still open.

- Mark every story in the current view as read with ⌘K, or the selected story and those below it with ⌥⌘K. Both cover all pages and filters. A banner offers Undo, and ⌘Z restores exactly the earlier read marks. Mark Page Read and its confirmation are gone.
- Triage from the keyboard: N opens the next unread story (wrapping to the top), M toggles read, S saves and O opens the original. Single keys never act while you type.
- New libraries mark a story read 750 ms after you select it. Existing libraries keep their setting. Under the Unread filter the story now gets marked too and stays listed until you move on.
- A change made while another was saving, such as a delayed read mark, now waits its turn instead of being dropped.
- Built-in feeds declared in UTF-7, EBCDIC or another encoding that disguises markup are now refused, and the feed parser stops at any DTD declaration. Feeds in UTF-8, Latin, Windows and common CJK encodings still load.
- A damaged library file is now named as such, with recovery steps in Help → Backups and the Operations guide, instead of advice about storage limits. WireShadows then stops saving to that file so later read marks, edits and refreshes can't spread the damage.
- Refresh no longer builds a new date formatter and pattern for every story it stores. In paired test runs this cut processor time per batch of stories by an estimated 15–25 %. Stored dates are unchanged.
- The Mark All as Read button now uses the same color as Filters and dims only when it's unavailable. Before, it drew lighter than Filters even when enabled. The short notes shown at the top of the list, such as “No unread stories here.”, are now posted as VoiceOver announcements. Nobody has listened to them with VoiceOver yet.
- No data migration or new dependency.

## WireShadows 1.7.1 (build 9, local candidate, included in 1.8.0)

- Review followed changes directly in Timeline with ⇧⌘2. Unseen revisions have a text label. Mark Seen (⇧⌘M) acknowledges the displayed revision without clearing saved-search alerts or changing the read mark.
- See which quick filters are on even without accent color. Review all followed updates from a previously filtered list. The empty view distinguishes completed reviews from a search with no matches.
- Buffer decoded responses in bounded chunks. Redirects from built-in HTTPS sources use a fresh public request with socket checks. Some proxy-only networks may need a direct feed address. Custom feeds and agent endpoints keep their existing redirect restrictions.
- No data migration or new dependency. Quit the previous copy before following the [Mac installation instructions](docs/MAC_INSTALL.md). This candidate has no notarization.

## WireShadows 1.7.0 (build 8, local candidate, included in 1.8.0)

- Keep reading across pages with J and K. Marking a story read in Unread keeps you near the same row. Retry a failed page without losing the current page.
- Find related reports from a publisher in the story menu. See active advanced filters above results and clear them without starting over. Timeline shows changed fields and opens the newest entry first.
- Save edits with ⌘S. Editing pauses during a save, and draft generation waits for unsaved changes. Research Library offers a retry after read errors.
- Reuse URL validation data and cancel obsolete journal reads. Reject mismatched story IDs before displaying results.
- Keep the red-ring family icon through builds and packaging. The installer checks existing app identity and restores the previous app if final verification fails.

Quit the app before upgrading. This version adds no journal migration or dependency. See [Mac installation](docs/MAC_INSTALL.md) for verification and interrupted installs. This candidate has not been notarized or published.

## WireShadows 1.6.1 (2026-12-15, local candidate, included in 1.8.0)

- Choose a typeface, text size and compact list from Reading Options in the toolbar. Existing libraries keep their text size and start with serif text and excerpts.
- Light and dark reading surfaces use stronger metadata contrast. Open Original stays labeled in a narrow column. Share is in the toolbar and context menu.
- Compare reports in separate columns that stack in narrow windows. The inspector puts the publisher and website together.
- Find the review queue and alerts inbox at the top of Research Library. Expand Save Filters and Watch for Changes for watchlist tools. Notes and drafts have more writing space around the text.

## WireShadows 1.6.0 (2026-12-15, local candidate, included in 1.8.0)

Reading, first launch and reliability.

- **Faster first launch.** Start Reading on a new library now gets stories straight away and shows how many desks have been checked. New libraries start with 11 general desks. Markets, Polymarket and Weather are one click away in Settings → Desks.
- **Keyboard reading.** Press J and K to move between stories, and Space or Shift-Space to page through a story. Space at the end of a story moves to the next one. These keys never interrupt typing.
- **Save with ⌘S.** Saving a story moved from ⌘B to ⌘S.
- **Text size.** View → Bigger Text (⌘+), Smaller Text (⌘−) and Actual Size (⌘0). The line length grows with the text so lines stay comfortable to read.
- **Search in the toolbar.** Press ⌘F to search. Typing in the toolbar field opens Search and keeps what you typed.
- **Story inspector.** Press ⌃⌘I or click the info button to see the publisher, whether its source is working, when it last succeeded, the story's dates and revisions, and your read, saved and following state.
- **Attribution everywhere.** The publisher and Open Original stay visible on the Reports and Timeline tabs. Share is in the story action bar and the context menu.
- **Quicker navigation.** ⌘4 opens Search and ⌘5 to ⌘9 open the first five desks. The window title shows the section and the current publisher. WireShadows remembers your section and inspector between launches.
- **More dependable storage.** A failed save to the seen-story cache no longer leaves the cache stuck and silently drops later updates. The cache now opens when it is first needed instead of during launch.
- **Safer local API.** The optional bridge now refuses requests whose Host is not 127.0.0.1, localhost or [::1], which blocks DNS-rebinding web pages. Story IDs with hidden characters no longer match a different story.
- **Install script.** `scripts/install.sh` builds, signs, verifies and replaces the app in /Applications in one step, keeping your library untouched.


## WireShadows 1.5.0 (2026-12-15)

Local Apple Silicon build, based on Agent News Bot 1.4.0. API v1, the archival formats and the existing MIT license continue.

- Added a native reader with Today, Following, Saved, local cross-library search, adjustable typography, keyboard commands and light, dark and system appearance.
- Added independent read and follow state, revision timelines and wide or stacked comparisons of grouped reports.
- Added an offline help window and previewable reading digests with optional excerpts and local text export.
- Added opt-in Notification Center summaries with counts only, quiet hours and separate tracking for unseen changes.
- Added optional menu bar headlines that open the selected story in Today.
- Added per-source controls, health inspection and custom public RSS and Atom feeds with preview. Exchange custom feed lists locally with OPML.
- Kept the original story journal, source observations, saved searches, alerts, editorial approvals, exports, grouping repairs, delivery checkpoints and optional agent clients.
- Added a separate application identity, local profile and credentials. First launch can create, verify and import a legacy Mac backup. File → Back Up Research saves a live SQLite copy.
- Added a review step for single and multiple story handoffs. Disabled automatic agent discovery and the loopback listener by default.
- Reused grouping candidates during ingestion, moved snapshot export off the main thread and made failed saves retryable against the same batch.
- Retired the Linux product, Intel and universal packaging. Kept the independent Python recovery helpers and cross-version fixtures.
- Splitting a story imported from an older library now moves every membership record for the selected publishers. Later reports from those publishers stay with the separated story.
- A failed digest, OPML or other private export no longer leaves a truncated file at the chosen name, so retrying with the same name works.
- Redirects from built-in feeds now refuse the same special-purpose and private network ranges as custom feeds, including NAT64 and 6to4 forms of private addresses.

See [local validation](docs/VALIDATION.md) for test scope and open checks. The previous project's [1.4.0 notes](docs/history/RELEASE_NOTES_1.4.0.md) are historical.
