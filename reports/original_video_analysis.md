# Original screen recording, December 17, 2026

English · [한국어](original_video_analysis.ko.md)

## Recording and method

The private recording rec000545 shows the Other section of the alarm list in Korean and dark mode on an iPhone 15 Plus. Its 430×932 pt screen maps to 1290×2796 px at **3.0 px/pt**. The HEVC video has 1,193 frames in 20.03 s. The nominal rate is 60 fps, but the measured average is 59.52 fps with variable spacing. Times below use container timestamps.

The pipeline ran `analysis/detector.py`, `coordinate_tracker.py` and `statistics_analysis.py` in order, without hard-coded event times or coordinates. See [processed measurements](../data/processed/original_v2/).

## Measurements

- The learned switch thumb measured 111×72 px (37×24 pt). Its center was near x=1108 px when off and 1174 px when on. Row height H was 305.0 px or **101.67 pt**.
- Scroll offset S stayed at zero for the first 15.9 s, then increased by 98 px (32.67 pt) as the list moved down.
- The detector identified 14 switch changes across rows 0–5. Of 16 white-object candidates, eight were anomalous. Seven others coincided with a full-screen blur at 19.56 s near the end of recording, and one was a normal switch animation at 16.20 s.

G and T give the vertical centers of the white object and the changing switch. The last column measures the offset from the visible switch change.

| Event | Start (s) | Duration (s) | G (pt) | Clipped | Row r | T (pt) | S (pt) | Offset (s) |
|---|---|---|---|---|---|---|---|---|
| 0 | 3.995 | 0.38 | 108.16 | No | 2 | 413.16 | 0 | 0.00 |
| 1 | 6.408 | 0.38 | 8.54 | At top | 4 | 616.49 | 0 | 0.00 |
| 2 | 8.622 | 0.40 | 108.16 | No | 2 | 413.17 | 0 | 0.00 |
| 3 | 9.555 | 0.38 | 108.16 | No | 2 | 413.16 | 0 | 0.00 |
| 4 | 10.503 | 0.38 | 108.16 | No | 2 | 413.17 | 0 | 0.00 |
| 5 | 12.700 | 0.38 | 108.16 | No | 2 | 413.16 | 0 | 0.00 |
| 6 | 13.633 | 0.38 | 8.53 | At top | 4 | 616.50 | 0 | 0.00 |
| 8 | 17.395 | 0.38 | 38.50 | No* | 4 | 649.16 | 32.67 | 0.00 |

\* The battery icon overlapped the object, increasing its bounding box to 127×82 px.

All five manually noted times had a match. At 4.00, 6.50, 8.70, 13.75 and 17.70 s the nearest events were #0, #1, #2, #6 and #8 respectively. Three additional events (#3 at 9.56 s, #4 at 10.50 s and #5 at 12.70 s) coincided with row 2 transitions at the same position.

The isolated white shape had the usual thumb dimensions and no track. Its x position always matched OFF (369.3 pt) in this clip. It appeared on the first changing frame in both toggle directions and persisted about 0.38 s (23–24 frames). Only rows 2 and 4 produced this signal. Visual inspection of crops showed none for the six changes on rows 0, 1, 3 and 5. A row was faintly visible behind the blurred translucent header. When row 2 changed, the shape appeared sharply at that hidden row’s thumb position.

## Exploratory fits to eight events

| Model | Fitted values | Mean absolute error | Maximum |
|---|---|---:|---:|
| A. G = T − C | C=418.95 | 142.4 pt | 191.7 pt |
| B. G = T − S + C | C=−414.86 | 137.3 pt | 193.1 pt |
| C. G = T − nH | n=3 for row 2, 6 for row 4, selected per event | 0.60 pt | 2.06 pt |
| D. G = C | C=74.55 | 42.0 pt | 66.0 pt |
| **E. G = S + Y0 − (r/2)·H** | None fitted. Measured Y0=209.82 and H=101.67 | **0.60 pt** | 2.05 pt |

A, B and D fit poorly. E places the object at hidden row −r/2 relative to zero scroll. This is equivalent to C with n=1.5r. E also predicts no object for odd rows, consistent with all five odd-row changes here. For row 0 the predicted position overlaps its own thumb and cannot be checked. Top clipping shifts the visible center downward, which could explain the roughly 2 pt error in #1 and #6.

## Interpretation and limits

The position, duration and faint row behind the header are visible in the recording. Rendering a hidden thumb outside the header’s blur or clipping during a transition is one hypothesis. The video cannot identify the mechanism behind −r/2, including reuse or coordinate conversion. At 3× scale the 305 pt difference T − G on row 2 happens to equal the numerical row height in pixels. The 608 pt difference on row 4 weakens a simple unit-mix-up explanation.

This recording covers only three row/offset pairs, (2, 0), (4, 0) and (4, 32.67). Confidence intervals would have little value before independent validation. Proposed device checks cover rows 0–9 at multiple offsets, odd and even rows, top alignment without a hidden row, light mode and relaunching the app. For even r, E predicts G = S + 209.82 − 50.83r pt. A negative G places the predicted center offscreen.
