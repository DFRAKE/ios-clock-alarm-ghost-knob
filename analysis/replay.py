"""비식별 표로 가림막 점유 가설과 영상 정렬, 회귀 검사를 다시 계산해요."""

import argparse
import csv
from dataclasses import dataclass
from itertools import groupby
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "processed" / "replay"
REPORT = ROOT / "reports" / "replay-results.md"


def read(name):
    with (DATA / f"{name}.csv").open(encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def total(rows, key):
    return sum(int(r[key]) for r in rows)


@dataclass(frozen=True)
class Effect:
    row: int
    edge: str
    deadline: int


def replay(events, rule, lifetime=24000):
    """1초는 60000틱이에요. 첫 화면 시각을 요청 시각으로 가정해요."""
    require(rule in ("EDGE", "STATE", "TIMER", "FIX") and lifetime > 0, "규칙 또는 수명")
    active, owners, states = {}, {}, {}
    previous = -1
    for event in events:
        t, row, on = (int(event[k]) for k in ("ticks", "row", "on"))
        require(t > previous and row in (1, 2) and on in (0, 1), "시각 또는 행")
        require(states.get(row) != on, "값이 바뀌지 않은 입력")
        previous, states[row] = t, on
        active = {k: v for k, v in active.items() if v.deadline > t}
        owners = {k: v for k, v in owners.items() if v > t}
        if rule == "FIX":
            # 해당 행만 재시작하고 다른 행과 양쪽 가림막에는 접근하지 않아요.
            active[row] = Effect(row, "-", t + lifetime)
            yield "-", True, len(active)
            continue

        old = active.get(0)
        if old and old.row == row:
            yield old.edge, False, 1
            continue

        # 새 요청을 먼저 처리해요. 거절 시 점유 기한을 연장하지 않아요.
        edge = "D" if row == 1 else "U"
        if edge in owners:
            edge = "-"
        else:
            owners[edge] = t + lifetime
        # 취소하면 화면 가림은 즉시 복구하지만 점유 해제 시점은 다를 수 있어요.
        if old and old.edge != "-":
            if (rule == "STATE" and on) or (rule == "EDGE" and old.edge == "U"):
                del owners[old.edge]
        active[0] = Effect(row, edge, t + lifetime)
        yield edge, True, 1


def align(reference, clock, tolerance=25.05):
    """두 표의 첫 장면만 동기화해요. 동률이면 먼저 나온 표본을 사용해요."""
    for series in (reference, clock):
        times = [float(r["t_ms"]) for r in series]
        require(times and times[0] == 0 and all(a < b for a, b in zip(times, times[1:])),
                "시간 원점 또는 시각 중복·역행")
    for r in reference:
        t = float(r["t_ms"])
        near = min(clock, key=lambda x: abs(float(x["t_ms"]) - t))
        delta = round(float(near["t_ms"]) - t, 4)
        yield near["signal"] if abs(delta) <= tolerance else "?", delta


def observations():
    rows = read("directions")
    known = [r for r in rows if r["hidden"] != "?"]
    require(all(r["target"] in ("0", "1") for r in known), "대상 방향 결측")
    counts = [total([r for r in known if r["observed"] == r[k]], "count")
              for k in ("hidden", "target")]
    n = total(known, "count")
    yield f"- 손가락 표시 {total(rows, 'count')}구간 중 추적 가능 {n}구간에서 가려진 행과 {counts[0]}/{n}, 조작 행의 새 값과 {counts[1]}/{n} 일치했어요."
    for name, group in groupby(read("clips"), key=lambda r: r["input"]):
        clip = list(group)
        hits = total([r for r in clip if int(r["components"]) >= 3], "frames")
        yield f"- {name}의 1초 창에서 {hits}/{total(clip, 'frames')}프레임에 표시가 검출됐어요."
    candidates = read("automatic")
    stable = [r for r in candidates if r["stable"] == "1"]
    hits = total([r for r in stable if int(r["pixels205"]) >= 35], "count")
    yield f"- 자동화 후보 {total(candidates, 'count')}개 중 안정 구간의 검출은 {hits}/{total(stable, 'count')}개예요."
    scroll = read("scroll")
    require(all(r["old_count"] == r["recount"] and float(r["shift_px"]) == -132
                for r in scroll), "스크롤 대조")
    iou = min(float(r["iou_min"]) for r in scroll)
    yield f"- 별도 후보 {len(scroll)}건에서 132px 이동 보정 후 최소 겹침은 {iou:.2%}예요."


def comparison():
    blocks = [list(g) for _, g in groupby(read("chain"), key=lambda r: r["block"])]
    main = [r for group in blocks for r in group if r["scope"] == "main"]
    yield f"주 분석은 {len(blocks)}블록의 전체 {sum(map(len, blocks))}전환 중 {total(main, 'windows')}자리에 중복 등장한 고유 전환 {len(main)}개예요."
    yield ""
    for rule in ("EDGE", "STATE", "TIMER"):
        pairs = [(r, p) for group in blocks for r, (p, _, _) in zip(group, replay(group, rule), strict=True)
                 if r["scope"] == "main"]
        first, later = (sum(p == r[k] for r, p in pairs) for k in ("immediate", "observed"))
        yield f"- {rule}는 첫 표본 {first}/{len(main)}, 지연을 허용한 판정 {later}/{len(main)}가 일치했어요."
    ref, clocks = read("reference"), read("clock")
    require(len(ref) == 32 and total(ref, "anchor") == len(blocks[0]) == 8, "비교 분모")
    target = [r["signal"] for r in ref if r["anchor"] == "1"]
    require(target == [r["immediate"] for r in blocks[0]], "첫 블록과 표본 대조")
    yield ""
    yield "| 실행 | 규칙 | 전환별 첫 표식 | 시작점만 맞춘 일치 | 거리 초과 | 마지막 표식 오차 |"
    yield "|---|---|---|---:|---:|---:|"
    for run in ("1", "2"):
        for rule in ("EDGE", "STATE"):
            clock = [r for r in clocks if r["run"] == run and r["rule"] == rule]
            markers = [next(g) for _, g in groupby(clock, key=lambda r: r["phase"])]
            require([int(r["phase"]) for r in markers] == list(range(1, 9)), "단계 누락")
            path = [m["signal"] for m in markers]
            require(path == [s for s, _, _ in replay(blocks[0], rule)], "모형과 측정 불일치")
            aligned = list(align(ref, clock))
            score = sum(s == r["signal"] for r, (s, _) in zip(ref, aligned, strict=True))
            unknown = sum(s == "?" for s, _ in aligned)
            match = sum(a == b for a, b in zip(target, path, strict=True))
            last = float(markers[-1]["t_ms"]) - float(blocks[0][-1]["ticks"]) / 60
            yield f"| {run} | {rule} | {''.join(path)} ({match}/8) | {score}/32 | {unknown} | {last:+.1f}ms |"


def check_scene(r):
    ok = float(r["max_gap_ms"]) <= 50.1 and int(r["duplicates"]) == int(r["singles"]) == 0
    require(ok == bool(int(r["strict"])), "표본 판정 불일치")
    require(r["app_ok"] == r["positions"] == r["final_ok"] == "1", "최종값 또는 위치")
    require(int(r["changes"]) == int(r["starts"]) + int(r["busy"]) == len(r["path"].split("|")),
            "전환 수와 시작·거절 수 불일치")
    require(r["starts"] == r["returns"] and r["claims"] == r["releases"], "반환 누락")
    if r["mode"] == "FIX":
        require(ok and r["changes"] == r["starts"] == r["enlarged"]
                and r["neighbors"] == r["kept"] and r["claims"] == "0"
                and r["trail"] == "-" and set(r["path"].split("|")) == {"-"}, "FIX 회귀")


def regression():
    order = read("order")
    fixed = [r for r in order if r["mode"] == "FIX"]
    require(len(order) == 26 and all(r["final_ok"] == r["strict"] == "1"
            and r["starts"] == r["returned"] for r in order), "순서 실험")
    require(all(r["starts"] == r["expanded"] == str(len(r["pattern"])) and r["masks"] == "0"
                and set(r["pattern"]) == {"-"} for r in fixed), "순서 실험 FIX")
    require(len(fixed) == 6 and sum(r["source"] == "tap" for r in fixed) == 1, "입력 경로")
    pairs = [[r["last_gap_ms"] for r in order if r["mode"] == mode]
             for mode in ("BEFORE", "AFTER")]
    require(sorted(pairs[0]) == sorted(pairs[1]), "순서 대조의 간격")
    for mode, before in (("BEFORE", True), ("AFTER", False)):
        rows = [r for r in order if r["mode"] == mode]
        require(len(rows) == 5 and all((float(r["unclaim2_vs_request4"]) < 0) == before
                and r["pattern"] == ("DU-U" if before else "DU--") for r in rows), "해제 순서 대조")
        yield f"- {mode}에서 넷째 상단 신호가 {sum(r['pattern'][-1] == 'U' for r in rows)}/5회였어요."
    taps = total([r for r in fixed if r["source"] == "tap"], "starts")
    count = total(fixed, "starts")
    yield f"- 순서 실험 FIX는 내부 전환 {count - taps}회와 좌표 탭 {taps}회예요."
    yield ""
    yield "| 실행 | 엄격 통과 | 전환 | 확대 시작 | 재입력 누락 | FIX 시작·반환 | FIX 이웃 유지 |"
    yield "|---|---:|---:|---:|---:|---:|---:|"
    scenes, busy = read("scenes"), read("busy")
    require(len(scenes) == 70, "장면 수")
    for run, n in (("primary", 31), ("marker", 31), ("explore", 8)):
        rows = [r for r in scenes if r["run"] == run]
        require([int(r["scene"]) for r in rows] == list(range(1, n + 1)), "장면 중복·누락")
        for r in rows:
            check_scene(r)
            require(int(r["busy"]) == sum(b["run"] == run and b["scene"] == r["scene"]
                                          for b in busy), "재입력 누락 대조")
        fix = [r for r in rows if r["mode"] == "FIX"]
        count += total(fix, "starts")
        yield (f"| {run} | {total(rows, 'strict')}/{n} | {total(rows, 'changes')} | "
               f"{total(rows, 'starts')} | {total(rows, 'busy')} | {total(fix, 'starts')} | "
               f"{total(fix, 'kept')}/{total(fix, 'neighbors')} |")
    primary = [r for r in scenes if r["run"] == "primary"]
    marker = [r for r in scenes if r["run"] == "marker"]
    keys = ("scene", "case", "mode", "changes")
    require(all(a[k] == b[k] for a, b in zip(primary, marker, strict=True) for k in keys),
            "보완 조건 불일치")
    changed = sum(a["path"] != b["path"] for a, b in zip(primary, marker, strict=True))
    yield ""
    yield f"표식 보완 전후 첫 표식 경로가 달라진 장면은 {changed}/{len(primary)}개예요."
    yield ""
    yield f"FIX 합계는 반복을 포함해 {count}회예요. 내부 전환 {count - taps}회와 시뮬레이터 좌표 탭 {taps}회예요."
    yield ""
    for run in ("primary", "marker"):
        deferred = [r for r in read("deferred") if r["run"] == run]
        require(len(deferred) == 5 and all(r["ticks"] == r["local_ok"] == "1" for r in deferred),
                "지연 비교 조건")
        samples = sum(r["samples"] == "1" for r in deferred)
        residual = sum(r["run"] == run and float(r["area_pct"]) > 20 for r in busy)
        yield f"- {run}에서 한 갱신 뒤 재연결이 한 영상 표본 지연으로 보인 경우는 {samples}/5예요. 새 시작 없이 면적이 20% 넘게 커 보인 경우는 {residual}건이에요."
    yield ""
    yield "| 사후 PRE | 관찰 | 같은 간격으로 읽은 모형 | 모형의 첫 5표본 | 엄격 통과 |"
    yield "|---|---|---|---|---|"
    for r in read("posthoc"):
        if r["mode"] == "PRE":
            yield f"| {r['case']} | {r['observed']} | {r['sampled']} | {r['first_five']} | {r['strict']} |"


def render():
    return "\n".join(["# 비식별 자료 재검산", "", "[기준과 한계](replay.md) · analysis/replay.py로 다시 만들 수 있어요.",
                      "", "## 관찰", "", *observations(), "", "## 연속 전환", "", *comparison(),
                      "", "## 자체 앱 회귀", "", *regression(), ""])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="저장한 결과표와 대조해요.")
    args = parser.parse_args()
    result = render()
    if args.check:
        require(result == REPORT.read_text(encoding="utf-8"), "저장된 결과표와 달라요.")
        print("결과표와 일치해요.")
    else:
        print(result, end="")
