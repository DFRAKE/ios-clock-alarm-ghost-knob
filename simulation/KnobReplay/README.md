**English** · [한국어](README.ko.md)

# Model mask handling and switch magnification in UIKit

This simulator-only project draws four rows and deliberately injects faults into the display for comparison. For the standard UIKit experiment, see [AlarmReproduction](../AlarmReproduction/README.md).

The app sets the two central `UISwitch` values in code and changes the thumb, background and mask on the right. It has no connection to Clock and shares no target, bundle or launch path with the physical-device automation project.

## Build and run

Run this command from this directory with Xcode and an iOS 26 or later simulator SDK.

```sh
xcodebuild -project KnobReplay.xcodeproj -scheme KnobReplay \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ./DerivedData -disableAutomaticPackageResolution \
  CODE_SIGNING_ALLOWED=NO build-for-testing
```

This compiles the app and UI tests. To see the scenes, select the **KnobReplay** scheme and a 430 × 932 pt portrait simulator in Xcode, then choose Run or Test. The original experiment used iOS 26.4 at 60 Hz. Other sizes can clip the fixed display. The app rounds input intervals to whole refresh counts at 60 Hz, so elapsed time can differ.

- [Host.swift](KnobReplayHost/Host.swift) changes rows 1 and 2 a total of 150 times across 31 scenes. Each scene specifies order, initial values and relative times. The code determines exposure at each masked position. The small squares at the top encode `scene + 32 × transition step + 512`, least significant bit first.
- [VariantB.swift](KnobReplayHost/VariantB.swift) models a bug that borrows a mask from across the screen midpoint. STATE and EDGE release ownership at different times after restoring the display. DEFER reattaches a canceled mask on the next update.
- [VariantC.swift](KnobReplayHost/VariantC.swift) handles magnification. Reentering a shared slot from the same row can change its value without starting a new effect. FIX clears and restarts only the effect on that row. The completion handler checks the ownership token and animator.
- [Lab.swift](KnobReplayUITests/Lab.swift) launches the app and reads its completion marker. The app checks target positions, starts, returns, ownership, mask restoration and idle state. The six FIX scenes also check for 33 starts with no cancellations or mask borrowing across rows. These checks do not inspect pixels.

| Scenes | Comparison |
|---|---|
| 1–6 | Upper and lower exposure order over eight transitions, including a missing sixth signal |
| 7–10 | Roughly 333 ms for the first three transitions and a counterexample on the fourth |
| 11–16 | An earlier magnification remains visible on a repeated input to the same row |
| 17–21, 30–31 | Overlapping effects, mask return order and timing offsets |
| 22–24, 25–29 | Delay during 11 consecutive transitions and in groups of three |

The public project preserves the input sequences and fault branches, with revised window setup and automated checks. Scene checks run in memory without writing recordings or log files. The public build succeeded. On a separate copy, `KnobReplayUITests/Lab/testComparison` passed on the iOS 26.4 simulator (one test, zero failures, 77.111 s). Internal checks covered all 150 changes and 33 FIX starts. We did not remeasure pixels during this run.

The [earlier measurements](../../reports/replay-results.en.md) came from a separately instrumented build. This project excludes the supplementary refresh-index runs, the post hoc PRE comparison and the separate release-order experiment.
