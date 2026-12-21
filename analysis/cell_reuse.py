"""Recount the published UIKit observations. No device or video is accessed."""
import argparse
import csv
from collections import Counter
from pathlib import Path

DATA = Path(__file__).resolve().parents[1] / "data/processed/cell-reuse"


def read(name, data=DATA):
    with (data / (name + ".csv")).open(encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def require(ok, context):
    if not ok:
        raise ValueError(context)


def index(rows):
    mapped = {(r["case"], r["event"]): r for r in rows}
    require(len(mapped) == len(rows), "duplicate case/event")
    return mapped


def summarize(rows):
    """Count visibility independently of cell identity."""
    counts = Counter()
    for r in rows:
        same = r["fromCell"] == r["toCell"]
        seen = int(r["shape02"]) > 0
        counts[same, seen] += 1
    return counts


def check(data=DATA):
    events = index(read("observations", data))
    timing = index(read("timing", data))
    spans = index(read("candidates", data))
    require(events.keys() == timing.keys(), "timing keys")
    require(set(spans) == {k for k, r in events.items() if int(r["shape02"])}, "candidate keys")
    stages, modes, passes = Counter(), Counter(), Counter()
    for key, r in events.items():
        n = int(r["hits"])
        require(n >= 0 and n == int(r["shape02"]) == int(r["gray02"]), key)
        require(r["shape10"] == r["gray10"] == "0", key)
        require(r["target"] in ("4", "7") and {r["upper"], r["new"]} <= {"0", "1"}, key)
        require(r["direction"] == (r["upper"] if n else ""), key)
        stages[r["stage"], bool(n)] += 1
        modes[r["mode"], bool(n)] += 1
        if n:
            s = spans[key]
            require(n == int(s["count"]) == int(s["last_source_frame"]) - int(s["first_source_frame"]) + 1, key)
            require(abs(float(s["last_relative_ms"]) - float(s["first_relative_ms"]) - float(s["span_ms"])) < .02, key)
            require((float(s["center_x_px"]) > 1135) == bool(int(r["upper"])), key)
            require(r["mode"] == "reload" and r["target"] == "7", key)
        t = timing[key]
        gap = float(t["max_gap_ms"])
        require(abs(1000 * (float(t["gap_after_s"]) - float(t["gap_before_s"])) - gap) < .01, key)
        require(str(gap <= 50.1) == t["passes_50_1ms"], key)
        if gap <= 50.1:
            passes[r["mode"]] += 1

    excluded = read("exclusions", data)
    require(sorted((x["case"], x["reason"]) for x in excluded) ==
            [("B", "no_change"), ("deep_reload_1", "cancelled")], "excluded taps")
    for x in excluded:
        require(x["replacement"] == x["case"] + "_extra" and (x["replacement"], "1") in events
                and not any(k[0] == x["case"] for k in events), x["case"])

    confirm = read("confirm", data)
    require(sorted(c["id"] for c in confirm) == ["A1", "A2", "B_extra", "C"], "confirmation cases")
    for c in confirm:
        key = c["id"], "1"
        r = events[key]
        require(c["old07"] == r["fromCell"] and c["during02"] == c["stable02"] == r["toCell"], key)
        t = timing[key]
        require(abs(float(c["max_gap_ms"]) - float(t["max_gap_ms"])) < .01, key)
        require(int(c["strict"]) == (t["passes_50_1ms"] == "True"), key)
        require(c["status"] == "ok" and c["pool"] == ("1" if key[0] == "B_extra" else "0"), key)
        require(c["during07"] == c["stable07"], key)
        require((c["old07"] != c["stable07"]) == (r["mode"] == "reload"), key)
        require(c["hits"] == r["hits"] and r["mode"] == ("isolated" if c["pool"] == "1" else c["mode"]), key)
    require(stages == {("main", True): 4, ("main", False): 20, ("deep", True): 2,
                       ("deep", False): 4, ("confirm", True): 2, ("confirm", False): 2}, "stages")
    require(modes == {("reload", True): 8, ("reload", False): 4, ("local", False): 10,
                      ("reconfigure", False): 11, ("isolated", False): 1}, "modes")
    require(passes == {"local": 10}, "window coverage")
    require(summarize(events.values()) == {(True, True): 8, (False, False): 26}, "cell/visibility")
    control = read("control", data)
    require(sorted((r["initial"], r["side"]) for r in control) ==
            [("0", "0"), ("0", "1"), ("1", "0"), ("1", "1")], "reference sides")
    for r in control:
        expected = r["initial"] == r["side"]
        require(int(r["hits"]) == (23 if expected else 0), r["tag"])
        require(bool(r["duration_ms"]) == expected, r["tag"])
    require(sorted(float(r["duration_ms"]) for r in control if int(r["hits"]))
            == [399.5, 416.2], "reference clips")
    return "36 taps, 2 excluded, 34 transitions. Upper signal by cell path: 8/8 vs 0/26. Gap pass: 10/34."


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", required=True, help="validate the frozen data")
    parser.parse_args()
    print(check())
