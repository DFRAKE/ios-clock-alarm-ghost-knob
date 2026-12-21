# White thumb position and repeated input

English · [한국어](replay.ko.md)

[Results](replay-results.en.md) · [Anonymized tables](../data/processed/replay/) · [Recalculation](../analysis/replay.py) · [Simulator example](../simulation/KnobReplay/README.md)

## What the recordings establish

We measured the position, size and timing of bright regions. We inferred the hidden row and its switch state by tracking the list before and after scrolling. A white shape alone cannot identify which layer drew it or establish an alarm’s state.

- **Position.** Eight finger recordings yielded 163 intervals in which a location brightened and faded. Simultaneous top and bottom signals count twice. Of 100 traceable intervals, 56 had evidence before scrolling, 17 after and 27 on both sides. All 27 agreed. Direction matched the inferred hidden state in 78 of 80 OFF cases and all 20 ON cases. Always guessing left would give 78 matches. We excluded 63 untraceable intervals. The earlier 55/58 across five clips used different criteria and sampling.
- **Finger and automated tap.** Each window ran from −350 to +650 ms relative to the first clear ON frame at the tapped row. The first finger scene and automated scene differed in height by 2 px. The second finger scene illustrates an initially ON hidden row. Only the first of four planned automated transitions was recorded. The 27 ms gap from last OFF to first ON could hide a briefer change. Contact timing, input history and sampling intervals varied.
- **Automation controls.** In six older recordings, 96 of 100 candidates had at most 6 px of list movement. In reduced frames we looked for at least 35 pixels exceeding 205 and brightening by more than 45 since the previous sample, in two consecutive samples. Five candidates from a separate recording involved a neighboring row moving up 132 px. Translating the prior white region by that distance gave at least 99.52% overlap with the remaining 16–17 px fragments at the top. The two timing sources differed by about 167 ms in the last segment, so we did not infer input latency. We excluded these five candidates from defect counts.

## How well did the model fit?

The simulator intentionally models a stale claim. After an overlay returns to its original state, a lingering claim can prevent the next request from taking it. Changing only whether release came before or after the fourth request changed the upper signal in all five pairs. There is no internal evidence that Clock uses this mechanism.

1. **Offline replay.** Start each of five blocks empty and carry claims within the block. Treat each visible transition as a request. Expire claims at 400 ms before handling the new request. Cancel the prior effect after processing the request. A rejection does not extend the deadline. EDGE releases immediately if the prior overlay was at the top. STATE does so when the new visible state is ON. TIMER waits for expiry. Inputs outside the scoring window also affect state.
2. **Unique transitions.** Sixteen four-transition windows with the first two signals confirmed contained 64 slots but only 25 distinct transitions. EDGE matched 19/25 at the first sample. Allowing six later onsets increased that to 25/25. This rule requires onset at the first sample or within the next two, before the next transition, and persistence for at least two samples.
3. **Eight consecutive transitions.** Including the final transition beyond the main analysis, EDGE matched the first-marker sequence in both runs. Align only the first transition, then select the nearest model sample for each of 32 original samples, including the anchor. Distances above 25.05 ms are unresolved. The eighth markers were about 50 and 63 ms late. Gaps of 83.25 ms near transitions six and seven could obscure brief changes. Timing choices can change which rule fits better. We designed this model after examining the same cases, so these comparisons cannot measure independent prediction accuracy.

## Why check enlargement separately?

The primary run and the repeat with update markers each recorded 150 value changes and 146 enlargement starts. In two of the four missing starts per run, a prior effect still occupied about 49% more area than baseline at the first sample. An area-only test could count those as successes. FIX assigns a token per visible row and cleans up only that row. Checks cover starts and returns, neighboring effects, access to overlays and visible output. The 103 FIX inputs include repeats and a separate exploratory experiment. They do not represent independent trials or distinct users.

- The instrumented window began 200 ms before the first transition and ended 660 ms after the last. Strict review required surrounding samples, correct layout and restoration, unique timestamps and gaps ≤50.1 ms. From baseline center brightness ≤100 and white fraction ≤5%, two neighboring samples had to show center brightness ≥230, a rise ≥45 and white fraction ≥80%. The simpler first-marker rule required center brightness ≥230 and at least 55 horizontal lines with mean brightness above 205.
- Adding markers increased full-window passes from 23 to 31 scenes but changed two first-marker sequences. Of five reattachments deferred by one update, one in the repeat appeared two video samples (30 ms) later. Update and frame counts can differ.
- In the exploratory PRE variant the mask detaches first. On rejection it returns on the next update. In S the third transition occurred near 333 ms. The single lower signal on the **fourth** transition matched at the original sampling intervals, although two consecutive model samples showed it. In the eight-transition C8, transition six gave a false positive and failed strict review. The late lower signal on same-row re-entry A remained unexplained. UNDO restores immediately.

## Reading the tables

The [CSV directory](../data/processed/replay/) uses U for upper, D for lower, UD for both, `-` for below threshold and `?` for unobservable. Binary 0 and 1 denote false and true, or left and right for direction.

| File | Units and fields |
|---|---|
| directions.csv | Counts per combination. support records tracking evidence, observed the white shape’s direction, hidden the estimated state and target the tapped row’s new value. |
| clips.csv · automatic.csv · scroll.csv | components sums connected regions measuring 100–123 × 62–80 px above thresholds 180, 205 and 230. Frames need a sum ≥3. pixels205 counts consecutive bright pixels and iou_min is minimum intersection over union after motion correction. |
| chain.csv | Relative block time in 1/60000 s ticks, row 1 or 2, new state, inclusion, overlapping window count, immediate and delayed readings. |
| reference.csv · clock.csv | Relative milliseconds from first transition and location signals. anchor flags the original transition sample and phase gives model stage. Runs 1 and 2 are primary and marker repeat. |
| order.csv | 25 internally driven scenes and one coordinate tap scene. unclaim2_vs_request4 is release time of claim two minus request four time in milliseconds. |
| scenes.csv | App checks and video summaries per scene. path records first signals and trail includes intermediate changes. strict requires full-window coverage. enlarged counts initial area increases above 20%. |
| busy.csv · deferred.csv | Initial and peak area changes relative to baseline for missed starts, plus update counts, sample offsets and elapsed times for delay controls. local_ok checks only near the transition. |
| posthoc.csv | Eight exploratory scenes with reference signals, model readings at original intervals and the first five model samples. |

Run `python analysis/replay.py --check` to compare both saved reports. Use `--lang en` or `--lang ko` to select one. The script recomputes direction counts, claim rules, nearest-sample alignment and regression checks for returns, enlargement and masking. It checks saved strict ratings against gaps, duplicates and isolated samples. The tables cannot independently reconstruct raw pixels, row tracking, app event order or full windows. No device fix, alarm scheduling or ringing check was performed.

## Simulator verification

A separate public-project copy passed `KnobReplayUITests/Lab/testComparison` on iOS 26.4 simulator (one test, zero failures, 77.111 s). App checks included 150 changes across 31 scenes and 33 FIX starts. This run had no new pixel measurements and was excluded from the original tables and the 103 FIX inputs.
