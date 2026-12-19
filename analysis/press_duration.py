"""전환마다 '누름 길이'를 영상에서 잰다: 노브 폭이 늘어난 첫 프레임(눌림 시작) → 노브 x 가 움직이기 시작한 프레임.
손가락 접촉 시간의 대리값(추정). delay_v2.csv 가 먼저 있어야 한다.
사용: .venv/bin/python analysis/press_duration.py <detector 폴더>..."""
import sys, json
from pathlib import Path
import numpy as np, pandas as pd

def measure(d: Path) -> pd.DataFrame:
    s = json.loads((d / "summary.json").read_text()); m = s["knob_model"]; H = m["row_pitch"]; fps = s["meta"]["fps"]
    b = pd.read_csv(d / "blobs.csv"); dv = pd.read_csv(d / "delay_v2.csv")
    out = []
    for r in dv.itertuples():
        cy = r.target_cy_pt * s["scale_px_per_pt"]; f = int(r.judge_frame)
        w = b[(b.frame >= f - int(1.0 * fps)) & (b.frame <= f) & ((b.cy - cy).abs() < 0.2 * H)
              & (b.cx > m["x_min"] - 60) & (b.cx < m["x_max"] + 60) & (b.kind.isin(["knob", "knob_clipped", "anomaly"]))]
        if w.empty: out.append(np.nan); continue
        g = w.loc[w.groupby("frame").apply(lambda x: (x.cy - cy).abs().idxmin(), include_groups=False)].set_index("frame").sort_index()
        rest = g[g.index <= f - int(0.6 * fps)]
        if len(rest) < 3: out.append(np.nan); continue
        rw, rx = rest.w.median(), rest.cx.median()
        late = g[g.index > f - int(0.6 * fps)]
        wide = late[late.w > rw + 6]; mv = late[(late.cx - rx).abs() > 6]
        if wide.empty or mv.empty: out.append(np.nan); continue
        out.append((mv.index.min() - wide.index.min()) / fps)
    dv["press_s"] = np.round(out, 3)
    return dv

if __name__ == "__main__":
    allr = []
    for p in sys.argv[1:]:
        d = Path(p); r = measure(d); r.to_csv(d / "press_duration.csv", index=False); allr.append(r.assign(video=d.name))
    a = pd.concat(allr)
    a["gtype"] = np.where(a.ghost & (a.get("ghost_type") == "long"), "I(long)", np.where(a.ghost, "short", "none"))
    print(a.groupby("gtype").press_s.describe().round(3))
    print(a[a.ghost][["video", "change_t", "press_s", "ghost_type", "to_on"]].to_string(index=False))
    bins = pd.cut(a.press_s, [-1, 0.0001, 0.05, 0.1, 0.15, 0.25, 9])
    print(a.assign(I=a.gtype == "I(long)").groupby(bins, observed=True).I.agg(["sum", "count"]))
