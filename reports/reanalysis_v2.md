# Second pass on two finger recordings, December 18, 2026

English · [한국어](reanalysis_v2.ko.md)

[delay_v2.py](../analysis/delay_v2.py) produced the measurements for [rec135253](../data/processed/finger_135253/delay_v2.csv) and [rec160654](../data/processed/finger_160654/delay_v2.csv). This exploratory pass reuses the same recordings.

## What changed

- Count a transition only if the state visibly changes at the same screen y position. This keeps 55 of 116 entries in rec135253’s toggles.csv. Tracking errors during fast scrolling had inflated the earlier denominator of 81. For rec160654, 38 of 47 remain, as before.
- Compare thumb y coordinates between frames. Accumulated offset could appear stationary during flicks over 100 px per frame.
- Assign each white object once to the nearest preceding transition. Earlier counts allowed multiple assignments.
- For Y0/Y1, require the entire thumb to fall between the visually measured header edge (about 471 px) and tab bar edge (about 2550 px).

## Two patterns in the frames

| Pattern | Timing | Position | Duration | Events in rec135253 / rec160654 |
|---|---|---|---|---:|
| I. Stationary | Within ±0.05 s of a switch change | All four within 0.03 row heights of Y0−2H at status bar level | 12–43 frames (0.2–0.72 s) | 3 / 1 |
| II. Scrolling resumes | 0.02–0.13 s into motion resuming 0.18–0.42 s after a change | Hidden row behind header or right end of tab bar | Mostly 1–5 frames | 12 / 2 |

Objects appeared at OFF (x=1100–1108 px) and ON (1169–1174 px). When the hidden row appeared on, the object was on the right. This fits the hypothesis that its thumb briefly rendered without blur. Clear single-frame shapes were retained. A clipped object at 2.55 s in rec160654 without a preceding change remains unresolved.

## Pattern I by time since scrolling stopped

| Delay | Pattern I / transitions | Wilson 95% interval |
|---|---:|---:|
| Over 0.5 through 2 s | 4/44 (9.1%) | 3.6–21.2% |
| Other bins (0–0.5, 2–3, >3 s) | 0/47 (0.0%) | 0.0–7.6% |

Fisher’s exact p = 0.051. The four delays were 0.77, 0.90, 0.97 and 1.13 s. Three were second taps after the same stop.

## Pattern II by scroll onset

| Switch change in preceding second | White object within 0.4 s / scroll starts |
|---|---:|
| Yes | 9/30 (30.0%, 16.7–47.9%) |
| No | 1/8 (12.5%, 2.2–47.1%), the unresolved 2.55 s event |

Fisher’s exact p = 0.65. The sample is small.

## Comparison with earlier counts

The earlier counts for rec135253 (13/36 at 0.5–2 s, 0/29 at ≤0.5 s) mixed false transitions, duplicate assignments and both patterns. Combining the patterns under the new rules gives 3/7 at 0–0.5 s, 6/31 at 0.5–2 s, 0/7 at 2–3 s and 1/8 above 3 s. Only pattern I retains a weak association with the 0.5–2 s bin. Pattern II clusters around resumed scrolling shortly after a change.

## Limits and proposed follow-up

The two recordings have four stationary events and repeated taps within recordings. The 471/2550 px and ten-frame thresholds were chosen after viewing these clips. The original rec000545 showed even-row events without scrolling, so a delay after stopping is optional. Y0−2H is more consistent across pattern I events. Timing refers to first visible movement of the thumb. Finger contact time is unknown.

Proposed changes to M1 remain unimplemented here. Compare scrolling again within 0.3 s with waiting at least 2 s, vary and record Y0 to control header overlap, and include the status bar region (0–150 px) in detection.
