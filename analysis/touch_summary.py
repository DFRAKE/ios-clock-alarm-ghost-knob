"""E-TOUCH 실행 폴더 하나를 끝까지 분석한다(LLM 없이).
screen_N.mov → detector → coordinate_tracker → delay_v2 → 로그(press_toggle)와 순서·방향으로 짝짓기 → 방식별 집계.
사용: .venv/bin/python analysis/touch_summary.py <RUN_DIR> [--force]
출력: RUN_DIR/touch_trials.csv, RUN_DIR/touch_summary.md"""
from __future__ import annotations
import argparse, json, subprocess, sys
from pathlib import Path
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
PY = str(ROOT / ".venv/bin/python")
sys.path.insert(0, str(ROOT / "analysis"))
from delay_v2 import wilson  # noqa: E402


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(f"실패: {' '.join(cmd)}\n{r.stderr[-2000:]}")


def video_toggles(run_dir: Path, force: bool) -> pd.DataFrame:
    parts = []
    for i, mov in enumerate(sorted(run_dir.glob("screen_*.mov"), key=lambda p: int(p.stem.split("_")[1]))):
        det = run_dir / f"det_{mov.stem.split('_')[1]}"
        if force or not (det / "delay_v2.csv").exists():
            run([PY, "-I", str(ROOT / "analysis/detector.py"), str(mov), "--out", str(det), "--no-render"])
            run([PY, "-I", str(ROOT / "analysis/coordinate_tracker.py"), str(det)])
            run([PY, "-I", str(ROOT / "analysis/delay_v2.py"), str(det)])
        d = pd.read_csv(det / "delay_v2.csv"); d["segment"] = i
        parts.append(d)
    return pd.concat(parts, ignore_index=True) if parts else pd.DataFrame()


def log_presses(run_dir: Path) -> pd.DataFrame:
    rows = [json.loads(l) for l in (run_dir / "qalog.jsonl").read_text().splitlines() if l.strip()]
    p = [r for r in rows if r.get("event") == "press_toggle" and r.get("changed")]
    return pd.DataFrame(p)


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("run"); ap.add_argument("--force", action="store_true")
    a = ap.parse_args(); rd = Path(a.run)
    v = video_toggles(rd, a.force).sort_values(["segment", "change_frame"]).reset_index(drop=True)
    lg = log_presses(rd).reset_index(drop=True)
    # 짝짓기: 로그 순서대로, 다음 영상 전환 중 방향(to_on)이 같은 첫 것
    j, rows, unmatched = 0, [], 0
    for _, r in lg.iterrows():
        want = not bool(r.from_on)
        k = j
        while k < len(v) and bool(v.to_on[k]) != want:
            k += 1
        if k >= len(v):
            unmatched += 1; continue
        x = v.loc[k].to_dict(); x.update(mode=r["mode"], dur_s=r.dur_s, label=r.label, call_s=r.call_s, mid_y_pt_log=r.mid_y_pt)
        rows.append(x); j = k + 1
    t = pd.DataFrame(rows)
    t.to_csv(rd / "touch_trials.csv", index=False)
    out = [f"# E-TOUCH 집계 `{rd.name}` (실측)", "",
           f"로그 전환 {len(lg)}건, 영상 전환 {len(v)}건, 짝지음 {len(t)}건, 못 지음 {unmatched}건", ""]
    if len(t):
        t["I"] = t.ghost & (t.get("ghost_type") == "long")
        out += ["| 방식 | 누름(s) | 전환 | 흰 객체(전체) | 유형 I(long) | 유형 I Wilson 95% |", "|---|---:|---:|---:|---:|---:|"]
        for (m, dsec), g in t.groupby(["mode", "dur_s"]):
            k, n = int(g.I.sum()), len(g); lo, hi = wilson(k, n)
            out.append(f"| {m} | {dsec} | {n} | {int(g.ghost.sum())} | {k} | {100*lo:.1f}–{100*hi:.1f}% |")
        out += ["", "흰 객체가 잡힌 전환:", ""]
        cols = [c for c in ["mode", "dur_s", "change_t", "to_on", "delta_s", "ghost_type", "ghost_y_px", "ghost_x_px", "ghost_frames", "cand", "segment"] if c in t]
        g = t[t.ghost]
        out.append("```\n" + g[cols].to_string(index=False) + "\n```" if len(g) else "(없음)")
    (rd / "touch_summary.md").write_text("\n".join(out) + "\n")
    print("\n".join(out))


if __name__ == "__main__":
    main()
