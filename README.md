**English** · [한국어](README.ko.md) · [Experiment design](docs/experiment-design.md) · [Troubleshooting](docs/troubleshooting.md)

# iPhone Clock alarm UI glitch — a white circle flashes under the + button

Turn an alarm on or off near the bottom of the list and you may see a switch flicker under the `+` button at the top for about 0.4 seconds. **The white circle usually lined up with the state of an alarm hidden behind the header.** We found no evidence that this other alarm changed state.

[Follow-up and cross-check](reports/reload-timing.md) · The same cell went to the hidden row in all three simulator conditions. We observed flashes in 5/5 immediate reloads, 11/11 queued reloads and 0/5 reloads deferred by about 0.6 s.

[Run the UIKit app](simulation/AlarmReproduction/) · [How cell reuse works](docs/cell-reuse.md) · [Measurements and limits](reports/cell-reuse.md) · [Experiment log](EXPERIMENTS.md)

## Watch the Clock app on an iPhone

<img src="media/ghost_knob_slow.gif" width="300" alt="White switch thumb flashes near Edit and + as the lower alarm turns off, at quarter speed">

Watch the space between Edit (편집) and `+` as a finger turns **03:07** off. A white switch thumb briefly appears where the **02:20** alarm sits behind the translucent header. It lines up with the OFF position of the hidden switch.

This 0.25× GIF comes from a downscaled USB capture at about 50 fps on an iPhone 15 Plus running iOS 27.2.1. [Watch the 2-second clip at normal speed](media/ghost_knob_1x.mp4) to see repeated toggles.

## Reproduce a similar flash with UIKit

Our simulator app uses a standard `UITableView` and `UISwitch`. It never draws an extra white circle or forces the header to reveal a switch. Both panels show the lower alarm turning on. Watch the area under `+`.

![A full reload on the left produces an upper flash. Updating one row on the right shows no flash in the captured frames.](media/row-update.en.gif)

*iPhone 15 Plus simulator · iOS 26.4 · XCUITest · 0.25× speed. The clips line up at the first clear frame showing the lower switch on. The GIF holds the preceding frame across gaps in the recording.*

- **Observation** — Across 34 valid transitions, the tapped cell went on to display the upper alarm 8 times. We detected the flash in all 8 and in none of the other 26. This groups several test conditions by the observed path of the cell.
- **Candidate fix** — Updating only the tapped row with `reconfigureRows(at:)` kept its cell in place. The flash returned when we restored full reloads. Gaps in the recording prevent us from ruling out a flash between samples.
- **Hypothesis** — Part of the switch animation may have remained visible at the new location. We do not know how Apple implements this screen.

Follow the [build and test instructions](simulation/AlarmReproduction/) or check the [de-identified tables](data/processed/cell-reuse/) with the [validation script](analysis/cell_reuse.py). Neither path requires opening Clock or changing personal alarms.

[Cell diagram and code comparison](docs/cell-reuse.md) · [Measure your own recording](reports/cell-reuse.md#analyze-your-own-recording) · [Frame analysis code](analysis/measure_switch.py)

## Phone recordings and an earlier fault-injection model

Of 163 intervals with a white flash in finger recordings, we could track the hidden row in 100. The circle’s direction matched the hidden alarm’s estimated state 98 times and the tapped alarm’s new state 50 times. These counts do not measure how frequently the flash occurs.

The earlier model below implements its own masking and enlargement effects. Its trials are separate from the 34 standard-switch transitions above.

| Question | What we found |
|---|---|
| Did automated taps reproduce the flash in Clock? | In paired 1-second windows we detected it in 23/57 finger frames and 0/54 automated frames. Another 6 automation recordings yielded no detections in 96 stable intervals. We could not isolate the effect of input method. |
| How well did the fault-injection model match? | The position rule matched the first appearance for all eight transitions. Aligning only the first transition gave 25 matches across 32 samples in the main run and 24 in the repeat. |
| Did changing that model help? | Blocking access to the mask and managing enlargement per row let all 103 effects start and release, including repeats. We used 102 internal transitions and one simulator coordinate tap. This tells us nothing definitive about a fix in Clock. |

[Methods and counterexamples](reports/replay.md) · [Computed tables](reports/replay-results.en.md) · [Experiment log](EXPERIMENTS.md) · [Fault-injection model](simulation/KnobReplay/)

## Check the data without a device

Run these commands at the repository root with Python 3.10 or later. The first three use only the standard library and leave existing files unchanged.

```sh
python3 -B analysis/cell_reuse.py --check  # Check the cell and video measurements
python3 -B analysis/replay.py --lang en    # Compute the replay tables from CSV
python3 -B analysis/replay.py --check      # Compare both saved reports
python3 -B -m pytest -q tests/test_cell_reuse.py tests/test_replay.py  # Requires pytest
```

The [replay script](analysis/replay.py) uses relative times and state changes from the [public tables](data/processed/replay/) to evaluate release rules and realign visual signals. The tables cannot recover raw pixels or exact finger contact times.

## Recording environments

The initial Clock recordings used iOS 27.2.1. The [two reference scenes with different upper alarm states](data/processed/cell-reuse/control.csv) used iOS 27.3. Our UIKit models ran on the iOS 26.4 simulator. We did not compare incidence rates across OS versions.

### Initial device setup

- iPhone 15 Plus, iOS 27.2.1, dark mode, Korean UI, 430×932 pt at 3× (1290×2796 px)
- Mac running macOS 26.6.2, Apple M4, Xcode 27.2
- Python 3.13 with OpenCV, NumPy, pandas, SciPy and other packages in `requirements.txt`

## Earlier tools

1. **Video analysis** (`analysis/`)
   - `detector.py` learns the size, horizontal position and row spacing of normal switch thumbs. It flags white thumbs without a visible track.
   - `coordinate_tracker.py` and `delay_v2.py` estimate transition times, scroll stops and flash position relative to row spacing H.
   - `backtrack.py` and `backtrack_green.py` estimate the hidden alarm state from thumb position and the green tint visible through the header.
2. **Simulator fault injection** ([KnobReplay](simulation/KnobReplay/))
   - This standalone Xcode project varies mask ownership and animator lifetime. The app makes 150 internal changes to visible rows across 31 scenes. One UI test passed on the iOS 26.4 simulator. That run verified internal checks only. We did not remeasure pixels.
3. **Initial observation tools** ([legacy XCUITest](automation/XCUITest/))
   - These include simple UIKit and SwiftUI lists plus device automation. Initial manual inspection found no similar flash on the basic lists. We tested the fault-injection model and standard switch reuse separately afterward.

## Interpreting the early results

- In the first 5 recordings, 55 of 58 flashes matched the estimated hidden state. The later 8-recording analysis overlaps this sample. Do not add the two sets.
- Finger taps still produced the flash with automation attached, including observations more than 3 seconds after scrolling stopped. An active connection alone cannot always suppress it.
- Early checks in Settings and simple UIKit and SwiftUI lists relied on visual inspection. They cannot tell us whether the behavior is specific to Clock or common to the OS.

## Before using legacy tools

To include synthetic video detector tests, install `requirements.txt` in a virtual environment and run `python -B -m pytest -q tests`.

**No device automation is required for these checks.** The `plan` branch in `scripts/run_experiment.sh` can allow toggles without explicit opt-in, and its exit recovery conditions may differ. After scrolling, coordinates may point to the wrong alarm. We have not validated this path for safe use or rerun it on a phone. Both early backtracking scripts overwrite the same CSV. Use `analysis/replay.py` to check the published tables.

## Repository map

| Directory | Contents |
|---|---|
| `analysis/` | Video analysis and statistics |
| `automation/` | XCUITest project, early apps and recorder |
| `scripts/` | Setup, environment checks, experiments and analysis |
| `tests/` | Synthetic detector tests and data checks |
| `docs/` | Experiment design, debugging notes and troubleshooting |
| `reports/` | Analysis reports |
| `data/manual/` and `data/processed/` | Assignment sheets, blank forms and de-identified tables |
| `simulation/` | Simulator-only cell reuse app and fault-injection model |

## Scope and privacy

The repository includes a short Clock demonstration, simulator comparisons and an explanatory diagram. We keep other recordings, extracted frames, personal alarms and execution logs private. We have not verified exact contact times in Clock, its internal implementation, a device fix, or any impact on scheduling or ringing. The [experiment log](EXPERIMENTS.md) identifies unexecuted parts of the initial plan.
