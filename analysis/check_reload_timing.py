"""Check published attempt-level measurements. No video decoding or dependencies."""
import csv
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "data/processed/reload-timing"


def load(name, key="run"):
    with (ROOT / name).open(encoding="utf8") as f:
        rows = list(csv.DictReader(f))
    result = {r[key]: r for r in rows}
    assert len(result) == len(rows)
    return result


def check():
    assert __debug__, "Run without -O"
    trials = load("trials.csv")
    scores = load("detectors.csv")
    assert Counter(r["status"] for r in trials.values()) == {
        "valid": 35, "gap": 32, "no_transition": 2, "untrusted_video_clock": 19}
    assert set(scores) == {k for k, r in trials.items() if r["status"] != "no_transition"}
    valid, positives, tight = Counter(), Counter(), []
    for k, r in scores.items():
        t = trials[k]
        hit = int(r["original_tile_hits"]) > 0
        assert hit == (int(r["original_rule_bgr_frames"]) > 0) == (float(r["peak_off_delta"]) >= 80)
        assert all(int(r[f"alt_hits_{n}"]) == 0 for n in (185, 205, 225))
        group = k.split("_")[0]
        if hit:
            positives[group] += 1
        if t["status"] == "untrusted_video_clock":
            continue
        assert t["afterTappedValue"] == "1" and t["afterUpperValue"] == "0"
        if group in {"base", "delay"}:
            assert t["cell"] == "7" and t["afterTappedCell"] == "12"
        assert (int(t["hits"]) > 0) == hit
        ok = max(float(t["beforeGap"]), float(t["applyGap"])) <= 34
        assert ok == (t["status"] == "valid") and t["log_ok"] == t["control"] == "True"
        if ok:
            valid[group] += 1
            assert (t["cell"] == t["upper"]) == (group in {"pair4", "pair7", "base", "delay"})
            assert hit == (group in {"base", "pair4", "pair7"})
            if float(t["clockgap"]) <= 34:
                tight.append(hit)
    assert valid == dict.fromkeys("base delay iso4 iso7 pair4 pair7 row".split(), 5)
    assert positives == {"base": 7, "pair4": 10, "pair7": 10}
    assert (len(tight), sum(tight)) == (24, 10)
    runs = load("async.csv", "case")
    assert len(runs) == 16
    queued = []
    for k, r in runs.items():
        ok = max(float(r["beforeGap"]), float(r["applyGap"])) <= 34 and not int(r["sourceDuplicates"])
        assert ok == (r["strict"] == "True")
        assert r["afterTappedValue"] == "1" and r["afterUpperValue"] == "0"
        assert r["cell"] == "7" and r["afterTappedCell"] == "12"
        if ok:
            assert r["cell"] == r["upper"] and r["control"] == "True" and int(r["hits"]) > 0
            if k.startswith("async"):
                assert float(r["applyAfterEndMs"]) > 0
                queued.append(r)
    assert sum(k.startswith("async") for k in runs) == 14
    assert len(queued) == 11 and sum(r["clockStrict"] == "True" for r in queued) == 9
    lag = [float(r["lag"]) for r in queued]
    assert (min(lag), max(lag)) == (0.915, 2.044)
    print("Verified 35/88 retained trials, 86 detector comparisons and 11/14 queued reloads.")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O")
    check()
