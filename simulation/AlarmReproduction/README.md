**English** · [한국어](README.ko.md)

# Trace a switch across a table reload

[Follow-up and cross-check](../../reports/reload-timing.md) · The same cell went to the hidden row in all three simulator conditions. We observed flashes in 5/5 immediate reloads, 11/11 queued reloads and 0/5 reloads deferred by about 0.6 s.

[App source](AlarmQAHost/Host.swift) · [XCUITest](AlarmQAUITests/Lab.swift) · [Illustrated walkthrough](../../docs/cell-reuse.md)

This simulator-only UIKit app keeps 24 alarms in memory. It has no connection to Clock or your alarms. Each cell owns one standard `UISwitch`. The app uses no custom layer to draw the white thumb and injects no visual defect.

![Only the full reload on the left shows a white flash below the plus button in these recordings.](../../media/row-update.en.gif)

Tap the lower switch once. On the left the app reloads the whole list. On the right it updates only that row. Watch just below **+**. Both clips play at quarter speed and hold the previous frame during recording gaps. The original Korean label 편집 means Edit.

## Compare two updates

Open `AlarmQA.xcodeproj` in Xcode. Select the **AlarmQA** scheme and an iPhone 15 Plus simulator running iOS 26.4 in portrait at the default scale (430 × 932 pt).

In **Run → Arguments Passed On Launch**, set `-mode reload -upper 0`. The switch for alarm 02 sits behind the top bar. Tap 07 once and watch just below the + button. Run again with `-mode reconfigure -upper 0` to update only the tapped row. With no arguments, the app uses `local`.

| Argument | Effect |
| --- | --- |
| `-mode local` | Save the model value and update the current cell’s label. |
| `-mode reload` | Reload the entire table. Rows sharing a reuse identifier can exchange cells. |
| `-mode reconfigure` | Reconfigure just the tapped row, keeping its cell. |
| `-separate 1` | Give each alarm its own reuse identifier. Combine with `-mode reload` to prevent cross-row reuse during a full reload. |
| `-upper 0` or `-upper 1` | Start with alarm 02 off or on. |
| `-deep` | Place the center of switch 02 at 78 pt from the top instead of 97 pt. |
| `-confirm` | Schedule an intermediate snapshot 120 ms after the update. Check the log for the actual time. |

## Run the UI tests

Run these commands in this folder. The first line creates a dedicated simulator. To reuse a dedicated simulator, set `SIM` to its identifier instead.

```sh
SIM=$(xcrun simctl create AlarmReview-N1 com.apple.CoreSimulator.SimDeviceType.iPhone-15-Plus com.apple.CoreSimulator.SimRuntime.iOS-26-4)
xcrun simctl bootstatus "$SIM" -b
DD=$(mktemp -d)
xcodebuild -DVTSimulatorSetLocation="$HOME/Library/Developer/CoreSimulator/Devices" \
  -project AlarmQA.xcodeproj -scheme AlarmQA \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$DD" \
  -parallel-testing-enabled NO -disableAutomaticPackageResolution test \
  -only-testing:AlarmQAUITests/Lab/testContrast \
  -only-testing:AlarmQAUITests/Lab/testDeepReload0 \
  -only-testing:AlarmQAUITests/Lab/testMainReload0 \
  -only-testing:AlarmQAUITests/Lab/testMainReconfigure0
```

To run all 13 methods, remove the four `-only-testing` lines and the trailing backslash after `test`. Keep one selection to run a single method.

- **Main** covers three update modes and both initial states of 02 at 97 pt. Each run taps 07 → 04 → 07 → 04.
- **Deep** covers the same six combinations at 78 pt, tapping 07 once per run.
- **Contrast** starts a fresh instance for each condition at 97 pt with 02 off and taps 07 once. It runs a full reload (A1), a full reload with separate reuse identifiers (B), a single-row update (C), and a return to the original full reload (A2).

The tests check target geometry, whether the switch can receive a tap, and whether its accessibility value changes. **Passing these tests does not establish whether a flash occurred.** Compare recordings with model and cell logs separately. Keep any canceled attempt and record retries as separate runs.

## Follow a cell

Each launch resets `Documents/events.jsonl` in the app container. Copy it before launching again. Contrast leaves only A2 in the log. To keep all four logs, run each condition separately with the launch arguments above.

```sh
DATA=$(xcrun simctl get_app_container "$SIM" org.example.AlarmReproduction.AlarmQAHost data)
cat "$DATA/Documents/events.jsonl"
xcrun simctl shutdown "$SIM"
```

Within one launch, compare `rows.qa07.cell` in the `before` record for a tap on 07 with `rows.qa02.cell` in its `settled` record. Matching numbers with an unchanged `rows.qa02.model` mean the tapped cell now displays the upper alarm. Its switch stays with it, and `bind` applies the new alarm’s state. If `attached` is false immediately after the update, the cell assignment at that instant is unknown. The log cannot reveal the internal animation state of UIKit.

## Differences from the recorded experiments

The original main, position and confirmation runs used separate builds. This project combines them using the confirmation app as its base. Launch arguments select the initial position and intermediate sampling. Main runs now also log `separatePool`. The public tests assert each value change. The project uses a dedicated bundle identifier and only targets the simulator. It does not automatically repeat pilot or replacement runs.

The project preserves the original window setup. Xcode 27.2 warns about legacy window initialization and the `UIScene` lifecycle. Recheck geometry and cell assignments when migrating to another SDK.

## Verification of the public project

On Xcode 27.2 with the iPhone 15 Plus simulator running iOS 26.4, the four selected methods and the remaining nine passed in two batches. All 13 taps in the first batch and all 21 in the second produced the expected accessibility value changes.

After the first tap on 07 at 97 pt, cells 2 and 7 displayed alarms 02 and 07 with a single-row update. After a full reload, cells 7 and 12 displayed those alarms. Alarm 02 stayed off in both cases. Cell numbers can vary across launches. These runs did not include fresh pixel measurements. The [34 transitions analyzed from earlier recordings](../../reports/cell-reuse.md) are a separate sample.
