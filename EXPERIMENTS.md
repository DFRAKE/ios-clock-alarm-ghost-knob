**English** · [한국어](EXPERIMENTS.ko.md) · [Home](README.md)

# Experiment log

[Follow-up and cross-check](reports/reload-timing.md) · The same cell went to the hidden row in all three simulator conditions. We observed flashes in 5/5 immediate reloads, 11/11 queued reloads and 0/5 reloads deferred by about 0.6 s.

## N1 · Standard UIKit switches and cell reuse

[Implementation and observations](docs/cell-reuse.md) · [Run the app](simulation/AlarmReproduction/) · [Validation results](reports/cell-reuse.md) · [De-identified data](data/processed/cell-reuse/)

We toggled test alarms in a separate app on the iOS 26.4 simulator. We checked recordings for the white circle at the top and logged which cell displayed each alarm.

| Stage | Conditions | Valid transitions | White circle detected |
|---|---|---:|---:|
| Main | Upper switch center at 97 pt, three update methods × two upper states × four inputs | 24 | 4 |
| Supplemental | Center at 78 pt, first input only for the same six combinations | 6 | 2 |
| Confirmation | Center at 97 pt, upper alarm OFF, full reload → isolated reuse → one-row update → full reload again | 4 | 2 |

We recorded one canceled supplemental tap and one confirmation tap without a state change separately. We repeated each affected condition once. Of 36 inputs, 34 produced valid transitions. The table lists the planned condition order, with a separate replacement for the missed transition. All four confirmation windows failed the strict timing coverage check. These data cannot establish incidence, internal implementation or a successful fix in Clock.

## Follow-up analysis and fault injection

[Criteria and limits](reports/replay.md) · [Recomputed results](reports/replay-results.en.md) · [Simulator model](simulation/KnobReplay/)

| Scope | Unit | Result |
|---|---|---|
| Direction across 8 recordings | 100 traceable intervals out of 163 | Direction matched the estimated hidden state in 98 and the new tapped state in 50. |
| Finger and automated taps | Frames within paired 1-second windows | Finger 23/57, automated 0/54. Across 6 older automated clips, none of the 96 stable intervals among 100 candidates showed the signal. |
| Consecutive transitions | Primary set of 25 from 51 transitions in 5 blocks | EDGE matched 19 at the first sample and 25 when allowing a delay. |
| Release order | 25 internal scenes and 1 separate coordinate-tap scene | The upper signal appeared in 5/5 when release preceded the fourth request and 0/5 when release followed it. |
| Integrated model | 31 main scenes and 31 with added markers under the same conditions | Enlargement started 146 times out of 150 in each run. Strict coverage held in 23 and 31 scenes respectively. |
| Post hoc counterexamples | 8 additional scenes | Creating an isolated signal produced false positives elsewhere. 7 scenes passed strict review. |

The initial and later analyses share recordings and selection criteria. Their units and methods differ, so we keep the counts separate. The model changes and fixes apply only to our own UIKit app.

## Initial experiment history

**Measured** covers observations from video or logs and explicitly marked visual checks. **Invalid** indicates an excluded run. **Incomplete** indicates missing final results. Times are in Korea Standard Time. `recHHMMSS` identifies the recording start. A flash here means a white switch thumb without a visible track. The column n counts switch transitions unless otherwise specified.

| Date and time | Experiment ID | Conditions | n | Result | Status |
|---|---|---|---:|---|---|
| 2026-12-17 | rec000545 (original) | Finger, iPhone screen recording, list at top, almost no scrolling | 14 | 8 flashes, only on rows 2 and 4. Onset in the transition frame, about 0.38 s at the hidden thumb position under the header | Measured |
| 2026-12-18 13:23 | E-DEEP | XCUITest taps deep in the list, targets at y=413/616 pt | 4 | 0 flashes | Measured |
| 2026-12-18 13:34 | E-TOP | XCUITest taps at top, original Y0, twice each on rows 0–3 | 16 | 0 flashes | Measured |
| 2026-12-18 13:40 | E-HIDDEN-ON | XCUITest, hidden row or adjacent rows ON | 8 | 0 flashes | Measured |
| 2026-12-18 13:52 | rec135253 | Finger, iPhone screen recording with scrolling | 55 verified | 3 type I at Y0−2H, 12 type II events | Measured |
| 2026-12-18 14:12 | E-DELAY-1 | XCUITest drag_toggle, target delay 0–2.5 s after scrolling | 14 | 0 flashes. Actual intervals of at least 1.0 s prevented the intended timing | Measured |
| 2026-12-18 14:31 | E-DELAY-2 | Bypassed settling wait (`QA_FAST_TAP=1`), coordinate taps | 4 | 0 flashes. Stopped when the fifth tap missed | Measured |
| 2026-12-18 14:46 | E-DELAY-3 | Fixed 150 pt/s drag, coordinate taps | 44 | 0 genuine flashes. One false positive from another app | Measured, contaminated segment excluded |
| 2026-12-18 15:27 | E-DELAY-4 | Repeat of E-DELAY-3 | 26 | 0 flashes. Very few measured delays fell within 0.5–2 s | Measured |
| 2026-12-18 16:06 | rec160654 | Finger, iPhone screen recording | 38 | 3 flashes, 2 at the top and **1 under the tab bar** | Measured |
| 2026-12-18 23:11 | rec231101 | Finger, iPhone screen recording | 65 | 8 type I, 5 at Y0−H and 3 at Y0−2H within ±0.02H. 3 more than 3 s after settling | Measured |
| 2026-12-18 23:18 | E-TOUCH pilot | Six XCUITest touch variants including tap, timed press and slide | 12 | 12/12 transitions. Recording failed over Wi-Fi | Invalid, no recording |
| 2026-12-18 23:31 | E-TOUCH main | Six variants, 288 planned transitions | 23 in first 8 min | 0 flashes in first 23. Full count pending | Incomplete |
| 2026-12-18 23:51 | usb235100 | Finger, USB recording | – | Included in `backtrack.csv` | Measured |
| 2026-12-19 10:13 | E-ATTACHED-0 | XCUITest connected, finger input expected | 0 | No tap or transition | Invalid |
| 2026-12-19 10:23 | E-ATTACHED | XCUITest connected with 240 s wait after alignment, finger, USB 50 fps | About 18 | 5 flashes, all at Y0−H in the OFF position. An automation connection did not always suppress the effect | Measured |
| 2026-12-19 | BACKTRACK | 58 flashes in 5 finger recordings, hidden state inferred from thumb position and green tint | 58 flashes | 55/58 matched the hidden state (Fisher p=4.7e-6). No detected association with the tapped row’s new state (p=0.42) | Measured |
| 2026-12-19 | REPRO-UIKIT | Finger, UIKit UITableView + UISwitch, 101.67 pt rows, tab and navigation bars | – | No visible reproduction | Measured, user inspection |
| 2026-12-19 | REPRO-SWIFTUI | Finger, SwiftUI List + Toggle, TabView and NavigationStack | – | No visible reproduction | Measured, visual check |
| 2026-12-19 | CTRL-SETTINGS | Settings list, switch partly behind header and rapid repeated toggles | – | No apparent issue | Measured, visual check without video |
| 2026-12-19 | HIER-DUMP | Read-only XCUITest accessibility hierarchy of Clock | – | Table and cell roles, rows 101.7 pt, switches 63×28 pt, pinned Other header y=113–157 pt, Sleep section above, offscreen cells and switches present | Measured |
| 2026-12-19 | REPRO-UIKIT2 | Finger, UIKit app with upper section, pinned header and 70 rows based on hierarchy | – | No visible reproduction | Measured, visual check |

## Reading the initial summary

The early estimate of about 110 synthetic taps mixes missed conditions and partial counts. It cannot serve as a denominator in later checks. Multiple finger recordings showed the flash, as listed above.

## Initial work still outstanding

- M1 and M2 manual recordings, 24 trials each, and controls K1–K3 in the [experiment design](docs/experiment-design.md)
- Complete aggregation of the E-TOUCH main run
