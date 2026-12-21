**English** · [한국어](experiment-design.ko.md) · [Home](../README.md)

# Experiment design

This historical plan captured the initial requirements while the team awaited the E01–E08 handoff. The second design below takes precedence over the pilot. See the [experiment log](../EXPERIMENTS.md) for completed work.

## Variables

- S — actual scroll displacement measured by the driver in points. Record input drag distance separately.
- T — target switch midY in points from a snapshot immediately before the tap.
- G — vertical center of the anomalous object detected in video, converted from pixels to points.
- H — alarm row height in points, estimated from the median spacing of adjacent switches.

## Candidate models

A predicts G = T − C, B predicts G = T − S + C, C predicts G = T − nH and D predicts G = C.

## Sequence

Pilot of 30 trials (`scripts/make_plan.py`) → exploration → main study → independent validation on a different day after a reboot. Fit models using earlier data only.

## Classifying trials

- Valid — successful toggle, complete recording window and acceptable synchronization error.
- Hold — low detection confidence from blur or small objects.
- Invalid — automation error, missing recording or safety stop.

## Second design, 2026-12-18

This revision incorporates the second handoff and supersedes the pilot.

### Experiment IDs and priorities

E01 scroll distance, E02 row index and screen position, E03 object coordinates, E04 occurrence boundaries, E05 delay, E06 display settings, E07 functional impact, E08 device and version comparisons.

The revised priorities were E05 (delay after settling), then E03 (object position). The plan excluded ringing tests, update comparisons and changes to personal alarms.

### Exploratory observations

In the rec135253 finger recording, the 0.5–2 s group had 13/36 events (36.1%, Wilson 95% interval 22.5–52.4%), the ≤0.5 s group had 0/29 (0–11.7%) and the >3 s group had 0/8 (0–32.4%).

We chose these groups after seeing the results. Repeated taps after a single scroll violate independence. The proposed experiments would test this pattern again. The early automated estimate of 0 reproductions in about 110 transitions uses an approximate denominator. Interpretation requires remeasuring the stop-to-transition interval in video.

### Hypotheses to fix before examining new results

- H5 (E05) predicts a higher event rate at measured delays >0.5 s through 2 s than at ≤0.5 s.
- H3 (E03) places the white center within 0.25H of Y0−H, Y0−2H, Y1+H or Y1+2H. Y0 and Y1 are the centers of the first and last fully visible rows. H is measured on the same screen.
- Record relationships between scroll direction, toggle direction (ON/OFF) and upper or lower appearance as secondary observations.
- After remeasurement on 2026-12-18, retain H5 and H3 and also report type I and II separately. Type I appears with a transition while the list is still. Type II appears just as the list resumes moving. See the [second analysis](../reports/reanalysis_v2.md).
- H2a (type II) predicts a higher fraction of white objects within 0.4 s of scroll onset under D (scroll again within 0.3 s of switching) than under E (wait at least 2 s).
- H2b predicts D > F (scroll again without switching). Similar rates for E and F are a prediction only.
- H2c predicts a type II center within 0.25H of Y0−H, Y0−2H, Y1+H or Y1+2H and an x position matching the hidden switch’s current ON/OFF state. H2 came from rec135253 and rec160654, so evaluate it only with new M2 data.

### M1 · 24 manual trials, not run

**One scroll, one transition.** Repeated taps could carry effects from previous taps.

- Use one QA alarm. Verify its label, time, sound set to None and snooze disabled. Avoid scheduled alarm times.
- Center the target with hidden rows behind the header and tab bar. Keep the reference center within ±0.1 row of the reference position.
- A means immediately after settling, B about 1 s later and C about 3.5 s later. Analyze measured video delays alongside target conditions.
- Return to the start, reach the same framing with one final scroll, then tap the target once at the assigned time. Direction follows content motion. Never tap during the return.
- Begin each block OFF, alternate 6 times and finish OFF. If possible, record blocks 1–2 separately from 3–4. Keep other apps closed during capture.

| Block | Final movement | 1 ON | 2 OFF | 3 ON | 4 OFF | 5 ON | 6 OFF |
|---|---|---|---|---|---|---|---|
| 1 | Up | A | B | C | A | B | C |
| 2 | Down | B | C | A | B | C | A |
| 3 | Down | C | A | B | C | A | B |
| 4 | Up | A | C | B | A | C | B |

Each condition has 8 trials (4 ON, 4 OFF) balanced by direction. These 24 exploratory trials cannot establish a population rate.

### M2 · 24 type II trials, not run

Test whether resuming motion soon after switching triggers type II. Keep M1’s target, framing and precautions. Return to the start, reach the same framing and **wait at least 3 seconds** (an earlier type I subset had 0/25 in that window).

- D — tap once and scroll again **within 0.3 s**.
- E — tap once, **wait at least 2 s**, then scroll again.
- F — scroll again without tapping.
- Drag about one row without flicking in the assigned `followup_scroll` direction. Do not tap afterward.
- Begin each block OFF and finish OFF after four D/E transitions. F leaves the switch untouched.

| Block | Follow-up direction | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|---|
| 1 | Up | D | E | F | E | D | F |
| 2 | Down | E | D | F | D | E | F |
| 3 | Down | F | D | E | E | D | F |
| 4 | Up | F | E | D | D | F | E |

Each condition has 8 trials, 4 up and 4 down. D and E each include 4 ON and 4 OFF transitions. See the [balanced M2 assignment](../data/manual/m2_assignment.csv).

- Score −0.05 s through +0.4 s around follow-up onset (the last still frame). Record type I events at transition separately.
- Compare measured transition-to-scroll intervals of ≤0.5 s and ≥2 s. Report missed targets by assignment and measured timing.
- Use separate recordings for M1 and M2. The 24 trials are exploratory.

### Controls, not run

- K1 — scroll without taps to check spontaneous appearances and false positives.
- K2 — tap only after at least 3 s of stillness to measure a baseline.
- K3 — annotate one recording by hand to measure detector misses and false positives.

### Shared analysis rules for M1, existing videos and XCUITest

1. **Settling time** — Track text centers in multiple rows immediately before the transition. Use the first frame of at least 0.1 s with median displacement ≤0.01H per frame. Hold ambiguous cases.
2. **Transition time** — Take the first visible change of the target switch. Screen capture cannot establish finger contact time. Apply the same rule to XCUITest and keep call duration separate.
3. **Delay** — Subtract settling time from transition time. Record `tap_order` after the same scroll and compare first taps first.
4. **Positions** — For Y0−H, Y0−2H, Y1+H and Y1+2H, first document screen bounds and occlusion by header or tab bar. Keep pixels and points separate.
5. **Stationary thumbs** — Compare the same row before and after switching, correcting for displacement after scrolling. Score presence and position separately for clipped objects.
6. Label distant objects `other` and uncertain ones `hold`. The observed 0.38 s duration is not a fixed filter.

### Reporting

- Produce separate tables by assigned condition (A/B/C) and by measured delay.
- Compare ≤0.5 s with >0.5 s through 2 s. Report >2 s through 3 s and >3 s separately.
- Keep missed timings in the assigned group and report both analyses.
- Use Wilson 95% intervals as references under independent binomial assumptions. They establish neither causality nor device-wide rates.
- Plot events per valid trial by measured delay and scroll direction as a heatmap. Once coordinates are available, plot upper occlusion divided by H against relative object position.

### Recording fields

Use the [blank trial sheet](../data/manual/trials_template.csv) and [M1](../data/manual/m1_assignment.csv) and [M2](../data/manual/m2_assignment.csv) assignments (24 rows each). M2 adds `rescroll_s` (follow-up onset), `post_delay_s` (onset minus transition time), `ghost_type` (I/II) and `ghost_x_state` (ON/OFF position). Keep original video and logs local. Share only de-identified summaries.
