**English** · [한국어](troubleshooting.ko.md) · [Home](../README.md)

# Troubleshooting

> These notes cover the early device investigation. The [simulator app](../simulation/AlarmReproduction/) requires no physical device or settings changes. The legacy automation has not passed safety validation. Do not use it on personal alarms.

## Clock is missing from the simulator

The tested runtime did not include `com.apple.mobiletimer`. Observing Clock required a physical phone. Check driver logic first on the simulated `AlarmQAHost` list.

## The phone is missing from the device list

Check the USB connection and unlock the phone. Verify the computer before trusting it. Developer Mode under Settings → Privacy & Security may require a restart. Check the list with `xcrun devicectl list devices`.

## Signing fails on the first device run

The original setup used an Apple account under Xcode → Settings → Accounts and the runner bundle ID `<signing.bundle_prefix>.AlarmQAHost` (for example, `com.example.alarmqa.AlarmQAHost`). Check your own developer profile under Settings → General → VPN & Device Management before trusting it.

## A tap on an offscreen alarm hits a different row

Offscreen accessibility entries may report placeholder frames such as x=0 and y=−5876 or y=165. The intended sequence is `scrollUntilVisible(label:)` in time order, then `waitForSettle()`, then `tap()` on the switch element. Stop if the target is uncertain.

## Add Alarm appears on every launch

Clock restores its previous screen. The original `openAlarmTab()` routine cancels an open Add or Edit Alarm screen without saving changes.

## UI tests report “Timed out while enabling automation mode”

The original device setup used Settings → Developer → Enable UI Automation. The simulator-only workflow requires no change to this setting.
