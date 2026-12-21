# Recomputing the anonymized results

English · [한국어](replay-results.md)

[Methods and limitations](replay.md) · Regenerate with `python analysis/replay.py --lang en`.

## Observations

- Of 163 intervals in finger recordings, 100 could be tracked. The white thumb matched the hidden row in 98/100 and the tapped row’s new state in 50/100.
- finger1 had a visible signal in 23/57 frames in the one-second window.
- finger2 had a visible signal in 23/57 frames in the one-second window.
- tap had a visible signal in 0/54 frames in the one-second window.
- Among 100 automation candidates, the stable subset showed a signal in 0/96 cases.
- Across 5 separate candidates, minimum overlap after correcting for 132px of scrolling was 99.52%.

## Consecutive transitions

Across 5 blocks with 51 transitions, the main analysis covered 25 distinct transitions in 64 overlapping slots.

- EDGE matched 19/25 at the first sample and 25/25 allowing delayed onset.
- STATE matched 18/25 at the first sample and 24/25 allowing delayed onset.
- TIMER matched 17/25 at the first sample and 23/25 allowing delayed onset.

| Run | Rule | First markers | Aligned at start only | Out of range | Last marker error |
|---|---|---|---:|---:|---:|
| 1 | EDGE | UDUDU-UD (8/8) | 25/32 | 0 | +50.1ms |
| 1 | STATE | UDUDU--D (7/8) | 22/32 | 0 | +5.1ms |
| 2 | EDGE | UDUDU-UD (8/8) | 24/32 | 0 | +63.4ms |
| 2 | STATE | UDUDU--D (7/8) | 22/32 | 0 | +6.7ms |

## Simulator regression tests

- BEFORE showed the upper signal on the fourth request in 5/5 cases.
- AFTER showed the upper signal on the fourth request in 0/5 cases.
- FIX in the ordering experiment included 20 internal transitions and 1 coordinate tap.

| Run | Strict pass | Changes | Starts | Missed restarts | FIX starts and returns | FIX neighbors preserved |
|---|---:|---:|---:|---:|---:|---:|
| primary | 23/31 | 150 | 146 | 4 | 33 | 25/25 |
| marker | 31/31 | 150 | 146 | 4 | 33 | 25/25 |
| explore | 7/8 | 44 | 43 | 1 | 16 | 12/12 |

Adding markers changed the first-marker sequence in 2/31 scenes.

FIX totals include repeats, with 103 inputs across 102 internal transitions and 1 simulator coordinate tap.

- In primary, reattachment after one update appeared one video sample later in 5/5 cases. Area grew by over 20% without a new start in 2 cases.
- In marker, reattachment after one update appeared one video sample later in 4/5 cases. Area grew by over 20% without a new start in 2 cases.

| Post hoc PRE | Observed | Model at original spacing | First 5 model samples | Strict pass |
|---|---|---|---|---|
| S | D- | D- | DD--- | 1 |
| C8 | -- | D- | D---- | 0 |
| A | -DDD | ---- | ----- | 1 |
