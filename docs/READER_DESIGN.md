# WireShadows 1.6.1 design review

These scores are one design review from four perspectives, on a ten-point scale. The comparison uses the same offline fixture on Apple Silicon. An eight-hour user study and a VoiceOver walkthrough remain open.

| Perspective | 1.6.0 | 1.6.1 | Reason for the change |
| --- | ---: | ---: | --- |
| Long-session reader | 7 | 9 | Light paper and dark graphite separate the story from the list. Serif and System adapt to a 13–24 pt preference. The reader controls are available without leaving a story. |
| Researcher and editor | 7 | 8 | Report selectors sit with their evidence. Compact rows show more headlines. Review and alerts have direct entry points. The library still needs a wide window. |
| Accessibility and keyboard | 6 | 8 | Higher contrast, larger filter controls, spoken labels and a persistent Open Original label improve scanning. Narrow windows still use symbols for secondary actions. |
| Native Mac design | 7 | 9 | System accent, a quieter toolbar, adaptive byline and native popover replace repeated controls. The system sidebar and grouped forms retain their platform behavior. |

Compare the [previous reader](https://github.com/ShadowfetchStudio/WireShadows/blob/ea78ccca4de1aed10f50f93324cc111bbf239ca5/docs/images/reader.png) to the [current reader](images/reader.png) and the [previous comparison](https://github.com/ShadowfetchStudio/WireShadows/blob/ea78ccca4de1aed10f50f93324cc111bbf239ca5/docs/images/comparison.png) to the [current comparison](images/comparison.png). Both pairs show synthetic reports. The inactive window material in these captures mutes system button tints.

## How to check the design

Run `PYTHON=path/to/test/python bash tests/manual/render.sh path/to/new/output` with the test dependencies. The renderer uses disposable profiles, checks preference restoration and reset, and traverses 12 stories forward and back 100 times. This exercises the selection model without sending keystrokes.

| Surface | What to inspect |
| --- | --- |
| Story and Reports | 1089 × 780 split panes in both appearances. Check title wrapping, attribution, action order, excerpt, comparison and revision links. |
| Compact, large and narrow | 305 pt list and 370 pt reader. Check the 24 pt System face, hidden row excerpts, stacked reports and the primary action. |
| Timeline and inspector | Check dates, source information, health and saved state at 540 and 300 pt. |
| Library, editor, alerts, settings and search | Check button hierarchy, watchlist disclosure, source links and approval notices. |
| First run and recovery | Check fresh, legacy, review, backup and import paths with synthetic data. |
| Sources and other sheets | Check add feed, OPML review, digest, notifications, help and handoff. Handoff uses no external connection. |

For the old timeline detail color, calculated sRGB contrast against white and #1E1E1E was about 3.6 to 1 in both appearances. The new secondary text on the reading surface measures 6.9 to 1 in light and 9.1 to 1 in dark using relative luminance. These figures apply to those opaque color pairs only. Selected rows use the system foreground when highlighted. See Apple's guidance on [typography](https://developer.apple.com/design/human-interface-guidelines/typography) and [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars).

## Regression scope

The 1.6.0 baseline passed 531 tests with one skip. The 1.6.1 candidate passed 532 including compatibility, recovery and load cases. For a synthetic 10,000-story library with 50,000 events, the 95th percentile for latest-page queries was 11.2 ms before and 13.1 ms on the candidate. Across six query shapes it ranged from 7.5–11.5 ms before and 10.6–18.1 ms on the candidate. The candidate run overlapped rendering. These samples measure SQLite queries. Frame timing remains unmeasured. No query code changed.

The native window exposed Reading Options, the two typefaces, the size stepper and Compact List in the accessibility tree. Live keyboard automation was interrupted. The automated key handling tests cover typing and navigation. Test macOS 14 directly and run a sustained mixed reading session before making broader accessibility or endurance claims.
