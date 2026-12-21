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


def observations(english=False):
    rows = read("directions")
    known = [r for r in rows if r["hidden"] != "?"]
    require(all(r["target"] in ("0", "1") for r in known), "대상 방향 결측")
    counts = [total([r for r in known if r["observed"] == r[k]], "count")
              for k in ("hidden", "target")]
    n = total(known, "count")
    yield (f"- Of {total(rows, 'count')} intervals in finger recordings, {n} could be tracked. The white thumb matched the hidden row in {counts[0]}/{n} and the tapped row’s new state in {counts[1]}/{n}."
           if english else f"- 손가락 표시 {total(rows, 'count')}구간 중 추적 가능 {n}구간에서 가려진 행과 {counts[0]}/{n}, 조작 행의 새 값과 {counts[1]}/{n} 일치했어요.")
    for name, group in groupby(read("clips"), key=lambda r: r["input"]):
        clip = list(group)
        hits = total([r for r in clip if int(r["components"]) >= 3], "frames")
        yield (f"- {name} had a visible signal in {hits}/{total(clip, 'frames')} frames in the one-second window."
               if english else f"- {name}의 1초 창에서 {hits}/{total(clip, 'frames')}프레임에 표시가 검출됐어요.")
    candidates = read("automatic")
    stable = [r for r in candidates if r["stable"] == "1"]
    hits = total([r for r in stable if int(r["pixels205"]) >= 35], "count")
    yield (f"- Among {total(candidates, 'count')} automation candidates, the stable subset showed a signal in {hits}/{total(stable, 'count')} cases."
           if english else f"- 자동화 후보 {total(candidates, 'count')}개 중 안정 구간의 검출은 {hits}/{total(stable, 'count')}개예요.")
    scroll = read("scroll")
    require(all(r["old_count"] == r["recount"] and float(r["shift_px"]) == -132
                for r in scroll), "스크롤 대조")
    iou = min(float(r["iou_min"]) for r in scroll)
    yield (f"- Across {len(scroll)} separate candidates, minimum overlap after correcting for 132px of scrolling was {iou:.2%}."
           if english else f"- 별도 후보 {len(scroll)}건에서 132px 이동 보정 후 최소 겹침은 {iou:.2%}예요.")


def comparison(english=False):
    blocks = [list(g) for _, g in groupby(read("chain"), key=lambda r: r["block"])]
    main = [r for group in blocks for r in group if r["scope"] == "main"]
    yield (f"Across {len(blocks)} blocks with {sum(map(len, blocks))} transitions, the main analysis covered {len(main)} distinct transitions in {total(main, 'windows')} overlapping slots."
           if english else f"주 분석은 {len(blocks)}블록의 전체 {sum(map(len, blocks))}전환 중 {total(main, 'windows')}자리에 중복 등장한 고유 전환 {len(main)}개예요.")
    yield ""
    for rule in ("EDGE", "STATE", "TIMER"):
        pairs = [(r, p) for group in blocks for r, (p, _, _) in zip(group, replay(group, rule), strict=True)
                 if r["scope"] == "main"]
        first, later = (sum(p == r[k] for r, p in pairs) for k in ("immediate", "observed"))
        yield (f"- {rule} matched {first}/{len(main)} at the first sample and {later}/{len(main)} allowing delayed onset."
               if english else f"- {rule}는 첫 표본 {first}/{len(main)}, 지연을 허용한 판정 {later}/{len(main)}가 일치했어요.")
    ref, clocks = read("reference"), read("clock")
    require(len(ref) == 32 and total(ref, "anchor") == len(blocks[0]) == 8, "비교 분모")
    target = [r["signal"] for r in ref if r["anchor"] == "1"]
    require(target == [r["immediate"] for r in blocks[0]], "첫 블록과 표본 대조")
    yield ""
    yield ("| Run | Rule | First markers | Aligned at start only | Out of range | Last marker error |"
           if english else "| 실행 | 규칙 | 전환별 첫 표식 | 시작점만 맞춘 일치 | 거리 초과 | 마지막 표식 오차 |")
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


def regression(english=False):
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
        yield (f"- {mode} showed the upper signal on the fourth request in {sum(r['pattern'][-1] == 'U' for r in rows)}/5 cases."
               if english else f"- {mode}에서 넷째 상단 신호가 {sum(r['pattern'][-1] == 'U' for r in rows)}/5회였어요.")
    taps = total([r for r in fixed if r["source"] == "tap"], "starts")
    count = total(fixed, "starts")
    yield (f"- FIX in the ordering experiment included {count - taps} internal transitions and {taps} coordinate tap."
           if english else f"- 순서 실험 FIX는 내부 전환 {count - taps}회와 좌표 탭 {taps}회예요.")
    yield ""
    yield ("| Run | Strict pass | Changes | Starts | Missed restarts | FIX starts and returns | FIX neighbors preserved |"
           if english else "| 실행 | 엄격 통과 | 전환 | 확대 시작 | 재입력 누락 | FIX 시작·반환 | FIX 이웃 유지 |")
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
    yield (f"Adding markers changed the first-marker sequence in {changed}/{len(primary)} scenes."
           if english else f"표식 보완 전후 첫 표식 경로가 달라진 장면은 {changed}/{len(primary)}개예요.")
    yield ""
    yield (f"FIX totals include repeats, with {count} inputs across {count - taps} internal transitions and {taps} simulator coordinate tap."
           if english else f"FIX 합계는 반복을 포함해 {count}회예요. 내부 전환 {count - taps}회와 시뮬레이터 좌표 탭 {taps}회예요.")
    yield ""
    for run in ("primary", "marker"):
        deferred = [r for r in read("deferred") if r["run"] == run]
        require(len(deferred) == 5 and all(r["ticks"] == r["local_ok"] == "1" for r in deferred),
                "지연 비교 조건")
        samples = sum(r["samples"] == "1" for r in deferred)
        residual = sum(r["run"] == run and float(r["area_pct"]) > 20 for r in busy)
        yield (f"- In {run}, reattachment after one update appeared one video sample later in {samples}/5 cases. Area grew by over 20% without a new start in {residual} cases."
               if english else f"- {run}에서 한 갱신 뒤 재연결이 한 영상 표본 지연으로 보인 경우는 {samples}/5예요. 새 시작 없이 면적이 20% 넘게 커 보인 경우는 {residual}건이에요.")
    yield ""
    yield ("| Post hoc PRE | Observed | Model at original spacing | First 5 model samples | Strict pass |"
           if english else "| 사후 PRE | 관찰 | 같은 간격으로 읽은 모형 | 모형의 첫 5표본 | 엄격 통과 |")
    yield "|---|---|---|---|---|"
    for r in read("posthoc"):
        if r["mode"] == "PRE":
            yield f"| {r['case']} | {r['observed']} | {r['sampled']} | {r['first_five']} | {r['strict']} |"


REPORT_EN = REPORT.with_name("replay-results.en.md")


def render(lang="ko"):
    require(lang in ("en", "ko"), "Unsupported report language")
    english = lang == "en"
    if english:
        title = "# Recomputing the anonymized results"
        links = "English · [한국어](replay-results.md)"
        notes = "[Methods and limitations](replay.md) · Regenerate with `python analysis/replay.py --lang en`."
        sections = ("Observations", "Consecutive transitions", "Simulator regression tests")
    else:
        title = "# 비식별 자료 재검산"
        links = "[English](replay-results.en.md) · 한국어"
        notes = "[기준과 한계](replay.ko.md) · analysis/replay.py로 다시 만들 수 있어요."
        sections = ("관찰", "연속 전환", "자체 앱 회귀")
    lines = [title, "", links, "", notes]
    for name, generate in zip(sections, (observations, comparison, regression)):
        lines.extend(["", "## " + name, "", *generate(english)])
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check both reports unless --lang is set.")
    parser.add_argument("--lang", choices=("en", "ko"), help="Select output language (default ko).")
    args = parser.parse_args()
    if args.check:
        for lang in ([args.lang] if args.lang else ["ko", "en"]):
            path = REPORT if lang == "ko" else REPORT_EN
            require(render(lang) == path.read_text(encoding="utf-8"), f"Report differs: {path.name}")
            print(f"OK {path.name}")
    else:
        print(render(args.lang or "ko"), end="")
