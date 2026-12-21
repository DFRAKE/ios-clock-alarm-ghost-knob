**English** · [한국어](cell-reuse.ko.md)

# When the tapped cell displayed the covered alarm

[Follow-up and cross-check](../reports/reload-timing.md) · The same cell went to the hidden row in all three simulator conditions. We observed flashes in 5/5 immediate reloads, 11/11 queued reloads and 0/5 reloads deferred by about 0.6 s.

[Simulator app](../simulation/AlarmReproduction/README.md) · [Transition data](../data/processed/cell-reuse/observations.csv) · [Verification script](../analysis/cell_reuse.py)

We detected a new white mark at the top in all eight transitions where the cell that received the tap went on to display the covered alarm. We detected none in the other 26 transitions. Several transitions came from the same run. These observations cannot establish how frequently the effect occurs in Clock.

## Design and observations

We used XCUITest coordinate taps on an iPhone 15 Plus simulator running iOS 26.4 with Xcode 27.2 (430 × 932 pt, 3× scale). Each cell owns a standard `UISwitch`. The app draws no additional white mark. Alarm 02 sat behind the top bar. We tapped 04 and 07 and monitored 10 near the bottom.

| Phase | Upper switch center | Taps | Valid transitions | Upper detections |
|---|---:|---:|---:|---:|
| Main | 97 pt | 24 | 24 | 4 |
| Position check | 78 pt | 7 | 6 | 2 |
| Confirmation | 97 pt | 5 | 4 | 2 |

The main runs crossed three update modes with two initial states for 02. Each run switched 07 on, 04 on, 07 off and 04 off. The position check switched on 07 once per combination. One touch canceled during the position check. In confirmation B, the touch ended without changing the value. We kept [both exclusions](../data/processed/cell-reuse/exclusions.csv) and ran replacements separately. Neither counts as a negative observation. The table excludes pilots and no-tap checks.

| Update strategy | Transitions | Tapped cell reused for 02 | Upper detections |
|---|---:|---:|---:|
| local · update the current label | 10 | 0 | 0 |
| reconfigure · update one row | 11 | 0 | 0 |
| reload · full reload, shared identifier | 12 | 8 | 8 |
| isolated · full reload, one identifier per alarm | 1 | 0 | 0 |

**A full reload alone did not predict the outcome.** In the main full-reload runs, all four taps on 04 assigned a different cell to 02 and produced no detectable new mark. All four taps on 07 reassigned the tapped cell to 02. Whether we turned 07 on or off, the stored value of 02 stayed unchanged. The mark appeared on the left when 02 was off and on the right when it was on. We found no new candidate at 10 in any of the 34 transitions.

## Follow-up controls and scope of the change

Using one build, we relaunched the app with 02 off and switched on 07 once per run. We compared [intermediate and settled cell assignments](../data/processed/cell-reuse/confirm.csv). We ran the replacement for B after A2.

| Run | Intermediate sample after callback | Row displaying the original cell from 07 | Upper candidate frames |
|---|---:|---|---:|
| A1 full reload | 130.67 ms | 02 | 27 |
| B replacement · full reload with separate identifiers | 127.81 ms | 07 | 0 |
| C reconfigure one row | 127.05 ms | 07 | 0 |
| A2 restore full reload | 127.05 ms | 02 | 29 |

B restricted each cell to its original alarm, changing memory use as well as reuse behavior. It served as a diagnostic control. The app keeps alarms in order when their values change. In C we used `reconfigureRows(at:)` on the changed row alone. The cell stayed on that row at the sampled times and the recording showed no upper flash.

The switch may have become visible briefly after moving to another row while the tap effect was still active. We could not observe the animation internals or the cell’s attachment between samples. The tapped row, scope of reuse and update cost can vary together. The experiment cannot isolate a single cause or establish how Clock works or whether this change would fix it.

## Reading the recordings

- **Detection.** We compared brightness measurements from two 24 × 24 px regions at the upper switch with shape candidates from frame differences. The brightness check required at least 200 and an increase of at least 80 over baseline. Raising the shape detector’s brightness cutoff from 205 to 225 left the counts unchanged. At 97 pt a faint outline was visible at baseline. At 78 pt the on position overlapped the fixed + symbol.
- **Timing.** In the main runs, [candidate sequences](../data/processed/cell-reuse/candidates.csv) spanned 418.33–441.67 ms from first to last positive sample and 425–450 ms from first positive to next negative. At 78 pt with 02 off, a 173.33 ms gap followed the 193.33 ms positive span. In [two physical-device reference clips](../data/processed/cell-reuse/control.csv), the first negative came after 399.5 and 416.2 ms. OS, layout and input method differed, so these clips are outside the 34 transitions.
- **Coverage.** The [strict gap check](../data/processed/cell-reuse/timing.csv) includes samples bracketing the window from 50 ms before to 500 ms after the visible target transition. A gap crossing a boundary can exceed the entire window. Only the ten local transitions met the 50.1 ms limit. **All four confirmation runs and all 11 single-row reconfigurations exceeded it.** Short flashes could have gone unrecorded.

## Verify the published data

From the repository root, run `python3 analysis/cell_reuse.py --check`. The standard-library script checks CSV joins, denominators, cell paths against detections, direction, frame counts and gaps. With pytest installed, run `python3 -m pytest -q tests/test_cell_reuse.py` for regression tests. Neither command reruns the app or analyzes raw pixels.

- `case` identifies a run and `event` a transition within it. Compare cell numbers only within a run. `fromCell` identifies the tapped cell before input and `toCell` the cell displaying 02 after settling. `target_cell` tracks whether the target row kept, reconfigured, reused or replaced its cell.
- `new` and `upper` give the target’s new state and the upper alarm’s initial state (0 off, 1 on). `direction` uses 0 for left, 1 for right and an empty field for no detection. `hits` counts upper candidate samples. `shape` and `gray` count shape and brightness detections by row on the same frames.
- Candidate frame numbers start at zero. `relative_ms` measures time from the visible transition. `span_ms` runs from the first to the last positive sample. In control data, `side` is 0 for left and 1 for right. In confirmation data, `pool` is 0 for shared and 1 for per-alarm reuse. Raw recordings and device logs remain private.

## Analyze your own recording

The [frame analyzer](../analysis/measure_switch.py) takes a 1290 × 2796 recording of one simulator run and the matching `events.jsonl` in the same directory. Skip this section if you only need to verify the published CSVs. Keep recordings and logs outside the repository.

1. Pick one condition from the [app guide](../simulation/AlarmReproduction/README.md). For a full reload with 02 off, use `testMainReload0`. Lock portrait orientation, start recording, run only that test and stop recording after the last tap settles.
2. Copy the log from the app’s Documents folder before the next launch. Each recording must match a single launch. For main runs, verify the order 07 on → 04 on → 07 off → 04 off. Add `--pilot` for a single tap that turns on 07. The full Contrast sequence spans multiple launches and cannot be analyzed with one log.
3. Run the following from the repository root. Ensure FFmpeg and ffprobe are on your PATH. Choose a new private output directory.

```sh
python3 -m pip install -r requirements.txt
python3 analysis/measure_switch.py "$HOME/AlarmReview/video.mov" "$HOME/AlarmReview/measured"
```

Check `controls_ok` and `sequence` in `measure.json` first. Exclude failed runs from detection counts. A pass establishes the input conditions only. In `result`, inspect `thumb_candidate`, `gray_hit` and `coverage_ok` separately for targets 02 and 10. `measure.csv` contains relative times and connected components. `measure.png` shows crops in the order 02, 04, 07, 10. Keep all three outputs private.

For the public analyzer, only input and output path handling changed. We reprocessed the 16 recordings with valid transitions (six main, six position checks and four confirmations) at the default cutoff of 205 and with `--white 225`. All 32 frame-level CSVs matched their archived counterparts byte for byte. At each cutoff we also checked the shape and brightness counts for both regions across 34 transitions against the published table. Reprocessing the same recordings added no new observations.
