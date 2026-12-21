**English** · [한국어](reload-timing.ko.md) · [UIKit source](../simulation/ReloadTiming/) · [Earlier comparison GIF](../media/row-update.en.gif)

# A hidden switch flashed after a table reload

**Clock on iPhone 15 Plus, iOS 27.3.** A finger tap sometimes produced a white circle below + for about 0.4 s. The hidden alarm kept its setting. [Clock recordings](../README.md) include a separate iOS 27.2.1 clip. Automated taps did not reproduce the flash in Clock. Its implementation is unknown.

**Separate UIKit sample, iOS 26.4 simulator.** When 03:07 turned on, we saved ON for that alarm only. A full reload asked the table to populate its rows again. In the shared pool runs, the cell that had shown 03:07 (cell 7) now displayed 03:02, still OFF. A different cell (12) displayed 03:07, ON. The switch moved with its cell. No ON value was copied to 03:02. This explains why a visible thumb would be on the left. Why it became visible behind the header is unresolved.

## What changed the result?

The upper switch was OFF. Each run started a fresh app and tapped once with XCUITest. Counts are **runs with a new bright thumb-shaped region at 02 / retained runs**. Each row uses 07 unless indicated.

| Update | Tapped cell assigned to 02 | Flash |
|---|---|---|
| Shared pool, immediate reload | Yes | 5/5 |
| Shared pool, main queue with no requested delay (separate series) | Yes | 11/11 |
| Shared pool, 600 ms timer | Yes | 0/5 |
| Swap reuse identifiers with 02, immediate (04, 07) | Yes | 5/5 each |
| Keep identifiers per row, immediate (04, 07) | No | 0/5 each |
| Reconfigure tapped row only | No | 0/5 |

The shared pool allowed reassignment naturally. The swap deliberately controlled **which cell** was reused. Neither path draws a ghost. Queued updates started 0.915–2.044 ms after the pre-save marker, outside the synchronous handler. Timed updates started 627.78–629.98 ms after that marker. Reassignment alone did not predict a flash. A transient touch effect might remain visible when a switch changes rows quickly. We did not measure animation completion or layer composition. No timing threshold or fix for Clock follows from this.

For fixed row order and a change confined to one row, our sample uses `reconfigureRows(at:)` to preserve that cell. The timer was a diagnostic control.

## Recording and cross-checks

- [Original follow-up](../data/processed/reload-timing/trials.csv) — 88 attempts, 2 without a state change, 19 excluded with four recordings containing duplicate presentation timestamps, 32 over the 34 ms gap limit, 35 retained. Apparent backwards jumps occurred in processing. Exclusion was by recording for those four files. Exclusions varied by condition. The long-delay group lost 11 of 16 otherwise eligible runs to gaps, immediate lost 1 of 6, and single-row updates lost 12 of 17.
- [Queued series](../data/processed/reload-timing/async.csv) — 14 attempts, 3 excluded for gaps, 11 retained. One excluded run (async0101) also had a duplicate timestamp. Two extra instrumentation checks (base prefix) stay separate. The earlier [34 transitions](cell-reuse.md) and the comparison GIF are separate too.
- We checked the recorded presentation timeline from 50 ms before to 600 ms after each of two markers (before saving and before applying). A recorded frame can repeat. Also limiting the on-screen app clock gaps to 34 ms retained 24/35 and 9/11, with the same pattern. These are repeated simulator observations. A brief event between frames could be missed.
- [Antigravity review and detector recheck](../data/processed/reload-timing/detectors.csv) — across 86 transitions including excluded ones, the original shape rule on saved tiles and decoded BGR frames agreed on presence (27 positives, 15/35 retained). A post hoc center-brightness increase ≥80 agreed. The alternative detector with a surrounding ring scored **0/86** at all three settings. The ring overlapped the thumb. Brightness agreement cannot validate that detector. Excluded base_6 had 51 vs 52 positive frames, unresolved. Counts refer to transitions, not independent frames.

## Repeat the comparison

Open [ReloadTiming](../simulation/ReloadTiming/AlarmQA.xcodeproj) in Xcode. Run AlarmQA tests on an iPhone 15 Plus simulator, iOS 26.4, portrait 430 × 932 pt. [Lab.swift](../simulation/ReloadTiming/AlarmQAUITests/Lab.swift) runs one fresh launch per condition. [Host.swift](../simulation/ReloadTiming/AlarmQAHost/Host.swift) adds a clock and animation strip to aid recording. The bundled test checks the lower switch turns on. Watch below + separately. This demonstration combines the conditions from two series and does not regenerate the historical data.

Run `python3 analysis/check_reload_timing.py` from the repository root to verify counts from de-identified tables. In trials, cell/upper are the tapped cell before and upper cell after. Blank fields indicate no eligible measurement. Gap and lag units are ms. In async, applyAfterEndMs uses a marker just before callback return. Raw videos and logs stay local. The script does not remeasure pixels.
