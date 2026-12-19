"""토글마다 '스크롤이 멈춘 뒤 경과 시간'과 흰 객체(헤더 위 영역 abnormal) 유무를 표로 만든다.
사용: python analysis/ghost_timing.py <detector 출력 폴더> [--out ghost_timing.csv]
(coordinate_tracker.py 를 먼저 돌려 toggles.csv, scroll_offset.csv 가 있어야 함)"""
import argparse
import numpy as np, pandas as pd

def band_toggles(d: str, y_lo_pt: float, y_hi_pt: float, scale: float = 3.0, xmid_px: float = 1141.0) -> pd.DataFrame:
    """화면 y 구간(pt) 안의 노브만 따라가 OFF↔ON 전환 시각을 뽑는다(행 번호·누적 오프셋에 의존하지 않음)."""
    b = pd.read_csv(f"{d}/blobs.csv")
    b = b[(b.kind == "knob") & (b.cy > y_lo_pt * scale) & (b.cy < y_hi_pt * scale)]
    out, prev = [], None
    for f, g in b.groupby("frame"):
        r = g.iloc[(g.cy - (y_lo_pt + y_hi_pt) / 2 * scale).abs().argmin()]
        on = bool(r.cx > xmid_px)
        if prev is not None and on != prev[0] and f - prev[1] <= 3:
            out.append(dict(row=0, frame=int(f), t=float(r.t), to_on=on, cy_px=float(r.cy), cy_pt=float(r.cy) / scale))
        prev = (on, f)
    return pd.DataFrame(out)


def table(d: str, header_px: float = 480.0, footer_px: float = 2400.0, move_px: float = 1.5, target_row: int | None = None, band: tuple | None = None) -> pd.DataFrame:
    ev = pd.read_csv(f"{d}/events.csv")
    tg = band_toggles(d, *band) if band else pd.read_csv(f"{d}/toggles.csv")
    so = pd.read_csv(f"{d}/scroll_offset.csv", index_col=0); fr = pd.read_csv(f"{d}/frames.csv").set_index("frame")
    off = so.offset_px; mv = off.diff().abs() > move_px; moving = np.array(off.index[mv])
    ab = ev[ev.label == "abnormal"]
    rows = []
    if band: target_row = 0
    if target_row == -1:                       # 'auto': 토글이 가장 많은 행(실험의 대상 알람)
        target_row = int(tg.row.value_counts().idxmax())
    if target_row is not None:
        tg = tg[tg.row == target_row]          # 한 행만 보면 스크롤 중 토글도 믿을 수 있다
    for _, t in tg.sort_values("t").iterrows():
        f = int(t.frame)
        if target_row is None and mv.reindex(range(f - 3, f + 4)).fillna(False).any():   # 스크롤 중 생긴 가짜 토글 제외
            continue
        # 스크롤 정지 시각 = 토글 이후 처음으로 움직임이 멈춘 시점이 아니라, 토글 직전 마지막 움직임 프레임.
        # 토글 시점에 아직 움직이는 중이면 (토글 − 그 움직임이 끝나는 시각)이 음수가 된다.
        prev = moving[moving <= f]
        later = moving[moving > f]
        if len(later) and later.min() - f <= 3:            # 토글 직후에도 계속 움직이는 중
            run_end = later[np.append(np.diff(later) > 6, True)][0]   # 이 움직임 구간의 마지막 프레임
            since = fr.loc[f, "t"] - fr.loc[run_end, "t"]
        else:
            since = fr.loc[f, "t"] - fr.loc[prev.max(), "t"] if len(prev) else np.nan
        win = ab[(ab.start_t >= t.t - 0.05) & (ab.start_t <= t.t + 0.5)]
        hit = win[(win.cy_first < header_px) | (win.cy_first > footer_px)]   # 헤더 밑(위) 또는 탭 바 밑(아래)
        rows.append(dict(t=round(t.t, 3), to_on=bool(t.to_on), cy_pt=round(t.cy_pt, 1),
                         since_scroll_s=round(since, 3) if since == since else np.nan,
                         ghost=len(hit) > 0, ghost_cy_pt=round(hit.cy_first.iloc[0] / 3, 1) if len(hit) else np.nan,
                         side=("up" if hit.cy_first.iloc[0] < header_px else "down") if len(hit) else ""))
    return pd.DataFrame(rows).drop_duplicates("t")

if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("detdir"); ap.add_argument("--out", default="")
    ap.add_argument("--target-row", type=int, default=None, help="이 행의 토글만 본다(-1 = 자동)")
    ap.add_argument("--band", default="", help="'ylo,yhi'(pt) 이 화면 구간의 노브만 추적")
    a = ap.parse_args(); d = table(a.detdir, target_row=a.target_row, band=tuple(float(x) for x in a.band.split(',')) if a.band else None)
    bins = pd.cut(d.since_scroll_s, [-99, 0, 0.5, 1.0, 1.5, 2.0, 3.0, 99])
    print(d.groupby(bins, observed=True).ghost.agg(["sum", "count"]).rename(columns={"sum": "ghost", "count": "toggles"}))
    d.to_csv(a.out or f"{a.detdir}/ghost_timing.csv", index=False)
