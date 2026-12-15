# WireShadows 1.7.1 engineering review

December 15, 2026 · Apple M6 · macOS 27.2.1 · baseline 1.7.0 at `dec4934` → candidate build 9 at `1e4a854`

**Decision** — Suitable for local evaluation. Hold public distribution. This work builds on the [1.7.0 assessment](ENGINEERING_1_7.md). The [workspace product scorecard](../.ai-learning/PRODUCT_EXCELLENCE_1_7_1.md) preserves its own weights and leaves external comparison pending.

## Engineering and discovery

The prior review identified a gap between checking a redirect host and connecting, and a workflow that required repeatedly switching tabs. The scan covered tracked Swift, C, headers, scripts, JavaScript and module definitions, including 68 application Swift files. It included import and dependency inventory, Python syntax parsing, forced casts, blocking calls and unfinished-code markers. Focused human-readable review covered transport, feed cache validators, source health, reader filters, history, acknowledgment, keyboard commands, installer and packaging. The broader engine, journal, bridge, editor, import and recovery paths received regression coverage. This was not a line-by-line verification of every branch or a live test of every setting.

**Priority 1 — Protect requests and reduce processing.** The prior URLSession path appended a byte at a time and separately resolved redirect names before Foundation connected. A serial delegate now accepts bounded decoded chunks and sends one completed result. The first HTTPS redirect for a built-in public GET starts a fresh request through the existing libcurl adapter. It checks the actual destination on socket creation. No original cookies, credentials or validators are copied. Each subsequent HTTP status line resets captured validators. Four further HTTPS redirects are allowed within the remaining transfer budget. Custom feeds and agent requests continue to refuse redirects.

This design preserves the normal initial URLSession path and adds no service or dependency. A redirect requiring a proxy, a nonstandard port or an address outside the adapter’s accepted ranges may fail. The public adapter bypasses proxies. Synthetic policy tests and C callback tests exercise different parts of this path. A successful end-to-end redirected public TLS request remains unverified. Test representative publishers and network configurations before release.

**Priority 2 — Reduce repeat work.** Review Followed Updates opens Timeline on the newest retained revision, clears stale filters and labels unseen entries. The affected story and revision are still checked when writing. Merely viewing a change never acknowledges it. Moving to the next pending story preserves the review context. Showing the report comparison remains optional. The Timeline path skips unnecessary report decoding and propagates cancellation to the history worker.

## Product design

<img src="images/review-light.png" width="340" alt="A followed revision showing the earlier and updated excerpt in light appearance"> <img src="images/review-dark.png" width="340" alt="The same narrow revision review in dark appearance">

The date block moves below changes in review mode. Publisher attribution, Open Original and Mark Seen stay visible. A checkmark identifies active quick filters without relying on tint. After the last pending revision, the list offers a return to followed stories. Earlier versions could retain a publisher or Unread restriction when opening updates from Alerts. The regression fixture starts with both restrictions, finds the pending change, marks it seen, reopens the full list and verifies the bookmark and unread state survived.

The 38 native captures cover welcome, migration, settings, Story, Reports, Timeline, inspector, search, alerts, saved research, editor, source management, OPML, digest, backup and handoff preview. Review included compact lists, large type and the new 380-point light and dark layouts. The render harness also traversed 2,200 selections. Offscreen views lack some live system chrome. Inspect focus, VoiceOver, Full Keyboard Access, Increase Contrast, reduced motion, long translations and physical keyboard shortcuts in a live session. The Research Library still needs a wide window.

## Stress and performance

Ten measured invocations per variant and body, alternating order after one warm-up pair. Each creates a native Swift harness process, fetches a known body from a loopback server and verifies the decoded byte count. Medians include process startup. These results describe the native test harness without release optimization. They do not predict real internet latency.

| Response | Before ms | After ms | Peak RSS MiB before → after |
| --- | ---: | ---: | ---: |
| 64 KiB | 14.99 | 13.97 | 14.59 → 14.35 |
| 2 MiB | 54.83 | 15.19 | 22.33 → 20.98 |
| 2 MiB decoded from gzip | 54.73 | 15.29 | 22.42 → 18.46 |

The large responses took about 72% less elapsed time. User CPU for each large response went from 0.04 s to below the timer’s hundredth-second reporting resolution. This does not imply zero CPU use. The five offline jobs showed no consistent speed gain. In the controlled repeat, several medians were slightly slower, with the largest difference 0.85 ms on a returning save. There is no claim of faster local saves.

Use the isolated setup in [Contributing](../CONTRIBUTING.md) with separate pytest temporary roots. Run `python tests/manual/compare_transport.py <before-harness> <after-harness>` on the resulting trusted integration binaries. For model checks run `PYTHON=/path/to/test/python bash tests/manual/time_jobs.sh <new-directory> <checkout>`. It runs five paired first opens and reopens. For the controlled repeat, alternate the two compiled jobs executables on ten new seed_reader.py fixtures per version, each called job-fixture, running twice per fixture. Use isolated homes throughout. See the scorecard for individual results.

## Clean-user review and distribution

- A clean clone built an optimized ARM64 app with minimum macOS 14.0. The installer replaced a scratch 1.7.0 app. A second clean destination received the app extracted from the ZIP. Both launched under isolated profiles. The fresh welcome screen created no SQLite journal. Returning profiles retained 12 synthetic stories and passed SQLite integrity checks across repeated process termination and reopening.
- For launch measurements, sample NSRunningApplication.isFinishedLaunching every 10 ms. The first comparison used a previously launched baseline and brand-new candidate paths, which biased results. Repeating with ten newly copied paths each gave median 382 → 375 ms, with wide overlapping ranges of 256–467 and 251–436 ms. The first five and second five separately had slower candidate medians. These are fresh-path launches with uncontrolled system caches. They do not measure a true cold boot or time to useful live headlines.
- In three repeat launches per profile, welcome medians were 94 → 96 ms, and seeded reopen medians were 91 → 95 ms. Sampled one second after launch, seeded RSS was 172.77 → 172.81 MiB and CPU was 14.5% → 13.0%. Treat these small samples as inconclusive. Model restore medians across ten fixtures were 45.61 → 47.54 ms on first open and 23.68 → 23.40 ms on reopen. No startup or energy improvement is established.
- The opt-in suite passed **537 tests with no skips** in 141.24 s, including historical compatibility, the 10,000-story workload, network failures, interrupted reads and writes, archive recovery and installer rollback. The run used the baseline bundled recovery helpers, which did not change. Eight checks against the extracted candidate and installer also passed. The 25 transport-focused checks included the exact 4 MiB decoded limit, one byte over, gzip, cancellation and timeouts.
- Packaging verified a clean source commit, static resource allowlist, executable architecture, minimum OS, ad-hoc signature, extracted bytes, source archive and four checksums. The approved ICNS matched byte for byte. Packaging used the existing MIT license and bundled notices. No new entitlements, third-party packages, subscriptions or accounts. Filename checks found no tracked private key, profile database or environment file. This does not guarantee the absence of embedded secrets.
- The generated package reflects 1e4a854. Later changes to this report, the scorecard, benchmarks and documentation are outside the packaged source snapshot. The installed Mac app, real profile, build/ and dist/ were left alone. No publication, deployment or external messaging.

## Engineering assessment and final review

This is a separate estimate under the requested engineering weights. The workspace rubric remains incomplete without comparative evidence. The final pass was a reassessment by the same implementer. Independent external review remains open.

| Category | Cap | Before | After | Basis |
| --- | ---: | ---: | ---: | --- |
| Workflow and usability | 20 | 17 | 18 | Direct review, clear completion and a reproduced stale filter case. No human timing study |
| Reliability and correctness | 20 | 17 | 18 | Public redirect socket checks, exact decoded boundaries, cancellation and acknowledgment regression. Live redirects still open |
| Performance and efficiency | 15 | 13 | 14 | Repeated large-response improvements. Startup and memory caveats above |
| Engineering and maintainability | 15 | 12 | 12 | Reused the adapter and removed duplicate host lookup. Two transport paths still need integration coverage |
| Visual design and craftsmanship | 15 | 13 | 13 | Reduced Timeline clutter. Narrow states reviewed, but no extended study |
| Usefulness and innovation | 10 | 8 | 8 | Better access to existing evidence. No competitive ranking |
| Accessibility | 5 | 3 | 3 | Keyboard commands, checkmarks and labels added. Live assistive testing pending |
| **Provisional total** | **100** | **83** | **86** | Same engineering rubric as 1.7.0 |

Before wider use, test public redirect chains across constrained networks and check whether readers understand the scope of Mark Seen when several revisions are pending. Profile long sessions, GPU frame timing, disk writes, sustained memory and power with Instruments. Inspect the existing synchronous Keychain calls and forced dictionary casts in group repair. Run a real macOS 14 session, hosted CI, trusted Developer ID signing and notarization before public distribution. No release clearance follows from the score.
