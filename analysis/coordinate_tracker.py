"""검출 결과(blobs.csv)에서 영상 속 실제 좌표 관계를 뽑는다.

- 목록 스크롤 오프셋 S(t): 인접 프레임 노브 y 매칭 변화량의 중앙값을 누적
- 행 식별: row = round((cy - S(t) - y0) / H), y0 = 첫 프레임 최상단 노브 y
- 스위치 상태: 노브 cx 가 ON/OFF 위치 중간값보다 오른쪽이면 ON
- 전환(toggle): 같은 행의 상태가 바뀐 시점(전환 프레임 = 처음으로 반대 상태가 관찰된 프레임)
- 이벤트별 연결: 각 비정상 이벤트 시작 시각 이전(허용 창 안) 가장 가까운 전환을 대상 T 로 본다
출력은 모두 px 와 pt(= px / scale) 둘 다.
"""
from __future__ import annotations
import argparse, json
from pathlib import Path
import numpy as np
import pandas as pd


def scroll_offset(k: pd.DataFrame, pitch: float) -> pd.Series:
    frames = sorted(k.frame.unique())
    off, prev = [0.0], k[k.frame == frames[0]].cy.values
    for f in frames[1:]:
        cur = k[k.frame == f].cy.values
        d = [c - prev[np.argmin(abs(prev - c))] for c in cur if len(prev) and np.min(abs(prev - c)) < pitch / 3]
        off.append(off[-1] + (float(np.median(d)) if d else 0.0))
        prev = cur
    return pd.Series(off, index=frames, name="offset_px")


def toggles(k: pd.DataFrame, off: pd.Series, model: dict, min_stable: int = 3) -> pd.DataFrame:
    pitch, xmid = model["row_pitch"], (model["x_min"] + model["x_max"]) / 2
    y0 = k[k.frame == k.frame.min()].cy.min()
    k = k.assign(offset=k.frame.map(off))
    k["row"] = np.round((k.cy - k.offset - y0) / pitch).astype(int)
    k["on"] = k.cx > xmid
    out = []
    for row, g in k.sort_values("frame").groupby("row"):
        states = g.on.values; frames = g.frame.values; t = g.t.values; cy = g.cy.values
        cur, i = states[0], 0
        while i < len(states):
            if states[i] != cur:
                # 새 상태가 min_stable 프레임 이상 이어질 때만 전환으로 인정(애니메이션 떨림 제거)
                if all(states[i:i + min_stable] == states[i]):
                    out.append(dict(row=int(row), frame=int(frames[i]), t=float(t[i]), to_on=bool(states[i]),
                                    cy_px=float(cy[i]), offset_px=float(k.offset[g.index[i]])))
                    cur = states[i]
            i += 1
    return pd.DataFrame(out).sort_values("frame").reset_index(drop=True)


def link(events: pd.DataFrame, tg: pd.DataFrame, off: pd.Series, scale: float, window_s: float = 1.0) -> pd.DataFrame:
    rows = []
    for e in events.itertuples():
        prior = tg[(tg.t <= e.start_t + 0.1) & (tg.t >= e.start_t - window_s)]
        f0 = off.index[np.argmin(abs(off.index.values - e.start_frame))]
        r = dict(event_id=e.event_id, start_t=e.start_t, end_t=e.end_t, duration_s=e.duration_s,
                 G_px=e.cy_mean, G_pt=e.cy_mean / scale, Gx_pt=e.cx_mean / scale,
                 S_px=float(off[f0]), S_pt=float(off[f0]) / scale, clipped=e.clipped_any)
        if len(prior):
            p = prior.iloc[(prior.t - e.start_t).abs().argmin()]
            r.update(T_row=int(p.row), T_px=p.cy_px, T_pt=p.cy_px / scale, toggle_t=p.t, lag_s=e.start_t - p.t, to_on=bool(p.to_on))
        rows.append(r)
    return pd.DataFrame(rows)


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("detdir")
    ap.add_argument("--normal-events", default="", help="정상 UI 로 판정된 event_id(쉼표)")
    a = ap.parse_args()
    d = Path(a.detdir)
    s = json.loads((d / "summary.json").read_text()); m = s["knob_model"]; scale = s["scale_px_per_pt"]
    b = pd.read_csv(d / "blobs.csv"); ev = pd.read_csv(d / "events.csv")
    if "label" in ev.columns:
        ev = ev[ev.label == "abnormal"]
    k = b[b.kind == "knob"]
    off = scroll_offset(k, m["row_pitch"])
    tg = toggles(k, off, m)
    tg["cy_pt"] = tg.cy_px / scale
    tg.to_csv(d / "toggles.csv", index=False)
    off.to_csv(d / "scroll_offset.csv")
    lk = link(ev, tg, off, scale)
    lk.to_csv(d / "event_links.csv", index=False)
    pd.set_option("display.width", 220)
    print(f"전환 {len(tg)}건, 행 높이 H={m['row_pitch']:.1f}px ({m['row_pitch']/scale:.1f}pt)")
    print(tg.round(2).to_string(index=False))
    print(lk.round(2).to_string(index=False))


if __name__ == "__main__":
    main()
