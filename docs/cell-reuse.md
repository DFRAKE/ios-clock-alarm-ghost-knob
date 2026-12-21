**English** · [한국어](cell-reuse.ko.md)

# How the switch you tapped ended up behind the top bar

[Follow-up and cross-check](../reports/reload-timing.md) · The same cell went to the hidden row in all three simulator conditions. We observed flashes in 5/5 immediate reloads, 11/11 queued reloads and 0/5 reloads deferred by about 0.6 s.

[Run the app](../simulation/AlarmReproduction/README.md) · [Swift source](../simulation/AlarmReproduction/AlarmQAHost/Host.swift) · [Measurements and limitations](../reports/cell-reuse.md)

## Which alarm does the white thumb follow?

In both clips we turn on 03:07. Only the initial state of 03:02 differs. When 03:02 is off behind the top bar, the white thumb appears on the left. When 03:02 is on, it appears on the right.

![The lower switch turns on in both clips. The upper thumb appears on the left in the first clip and on the right in the second.](../media/cell-reuse.en.gif)

*UIKit test app · iOS 26.4 simulator · First tap in reload_0 and reload_1 · Quarter speed*

[Two finger taps in Clock](../data/processed/cell-reuse/control.csv) showed the same difference in direction. Each clip had 23 bright samples. The measured intervals were 399.5 and 416.2 ms. The GIF above shows XCUITest taps in a separate app with a different layout.

## One tap, two lines of code

Imagine a list of 100 alarms with room for seven on screen. The app needs to remember all 100 times and on/off states. It can display them with far fewer switches. Each row uses a **cell**, a view that holds a label and a switch. When one alarm scrolls out of view, its cell can display another alarm.

In our test app, a single tap can also trigger reuse without any scrolling. Here are the two key lines in the full-reload case.

```swift
values[id] = on         // Save the tapped alarm’s state
tableView.reloadData()  // Ask UIKit to rebuild the visible rows
```

You tap the lower switch **once**. The first line saves the lower alarm as on. The app immediately runs the second line. UIKit then asks the table’s data source for cells to display the visible rows again. There is no extra swipe or refresh gesture. The alarms stay in the same order. All alarm rows share the reuse identifier `"alarm"`, so UIKit can assign a different cell to each row. The exact assignment varies.

![Cell A starts on the lower row and ends on the upper row. The upper alarm stays off and only the lower alarm turns on.](../media/cell-reuse-flow.en.png)

Follow **cell A** in the diagram. In [run A1](../data/processed/cell-reuse/confirm.csv), it was cell 7. It held the switch we tapped. After that tap, cell 12 displayed the lower alarm as **on**. Cell 7 now displayed the upper alarm, which was still **off**.

Each cell keeps its own switch. When the app assigns a new alarm to a cell, it sets the switch to match that alarm.

```swift
if toggle.isOn != on { toggle.setOn(on, animated: false) }
```

**Why was the thumb on the left?** The switch now represented the upper alarm, which was off.

**Why could we see the thumb at all?** That is still open. The logs identify the switch that ended up in the upper row. We never saw a white circle travel up the screen. A lingering touch effect might explain the flash, but we could not observe how UIKit composited the switch under the header. To test whether reuse mattered, we kept the rows in place and varied which cells they could use.

## What changed when we limited reuse?

In the [confirmation runs](../data/processed/cell-reuse/confirm.csv), we kept the upper alarm off and turned on the lower alarm at the same position. The first tap in B produced no value change. The table shows its replacement run.

| Run | Update | Did the tapped cell display the upper alarm? | Upper thumb |
|---|---|---|---|
| A1 | Full reload, shared identifier | Yes | Detected |
| B replacement | Full reload, one identifier per alarm | No | Undetected |
| C | Reconfigure the tapped row | No | Undetected |
| A2 | Restore the original full reload | Yes | Detected |

B still reloaded the entire list. A unique identifier for each alarm restricted each cell to its original alarm. This diagnostic control sacrifices some of the memory savings of reuse in long lists. C kept the shared identifier and updated only the row that changed.

```diff
 values[id] = on
- tableView.reloadData()
+ tableView.reconfigureRows(at: [IndexPath(row: row, section: 1)])
```

Here `row` identifies the changed alarm in the second section. The number and order of alarms stay fixed, so reconfiguring the existing cell is sufficient. Apps that sort enabled alarms to the top also need to update row order.

![The upper thumb appears in A1 on the left. No upper thumb was detected in the recorded frames of C on the right.](../media/row-update.en.gif)

*Left A1, right C · Aligned to the first clear frame showing the lower switch on · Quarter speed*

Both GIFs loop every 4.32 s. When the recording has a gap, the GIF holds the previous frame. All four confirmation runs exceeded the 50.1 ms maximum gap criterion. The longest gap for C was 95 ms. **An undetected flash could have fallen between samples.** See the [full results](../reports/cell-reuse.md) for all 34 transitions.
