"""2차 설계 분석 기준(docs/experiment-design.md "영상 분석 기준")으로 전환마다 지연·흰 객체 위치를 잰다.

정의 (모두 영상 px 기준, pt 는 /scale 로 병기)
- H: 같은 영상의 실측 행 간격(knob_model.row_pitch)
- 정지 시각 stop: 목록 오프셋 이동량 |Δ| <= 0.01H/프레임 이 0.1s 이상 이어지는 구간의 첫 프레임.
  전환이 그 구간 안이면 그 구간 시작, 움직임 중이면 다음 정지 구간 시작(지연 < 0 = 스크롤 중).
  영상 시작 이후 움직임이 한 번도 없었으면 stop 없음(no_scroll).
  (설계 초안은 글자 중심 추적이지만, 여기서는 행마다 있는 노브 y 로 오프셋을 잰다. 노브 전환은 x 만 바꾸므로 y 추적에 영향 없음)
- 전환 시각 change: 대상 스위치 노브의 cx 또는 폭이 직전 정지값에서 6px 넘게 처음 변한 프레임(눌림 늘어남 포함).
  손가락 접촉 시각이 아니다.
- tap_order: 같은 정지 구간 안에서 몇 번째 전환인지(1 = 첫 탭). 스크롤 중이면 0.
- Y0/Y1: 전환 프레임에서 검출된(크기 조건을 통과한 = 잘리지 않은) 노브 중 가장 위/아래 행 중심.
- 흰 객체: change −3프레임 ~ +0.5s 안에 시작한 abnormal 이벤트 중 헤더(cy<480px) 또는 탭 바(cy>2400px) 영역.
  시작 직전 0.25s 동안 같은 자리(Δx<=20px, Δy<=0.1H)에 흰 덩어리가 있었으면 원래 있던 정지 노브로 보고 제외(preexisting).
- 후보: up1=Y0−H, up2=Y0−2H, down1=Y1+H, down2=Y1+2H. 가장 가까운 후보와 0.25H 이내면 그 후보, 아니면 other.
사용: .venv/bin/python analysis/delay_v2.py <detector 폴더> [--name 이름]
"""
from __future__ import annotations
import argparse, json, ast
from math import sqrt
from pathlib import Path
import numpy as np
import pandas as pd

HEADER_PX, FOOTER_PX = 480.0, 2400.0
# 프레임 직접 확인(rec135253 영상): 헤더(상태 막대+편집/+ 막대) 아래 경계 ≈ 471px, 탭 바 위 경계 ≈ 2550px (1290px 폭 기준)
HEADER_BOTTOM_PX, TABBAR_TOP_PX = 471.0, 2550.0
LONG_FRAMES = 10   # 흰 객체 유형 구분: 10프레임(≈0.17s) 이상 = long, 미만 = short (구분용, 필터 아님)


def wilson(k: int, n: int, z: float = 1.959964):
    if n == 0:
        return (np.nan, np.nan)
    p = k / n; d = 1 + z * z / n; c = (p + z * z / (2 * n)) / d
    h = z * sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return (max(0.0, c - h), min(1.0, c + h))


def frame_still(fr: pd.DataFrame, H: float) -> pd.Series:
    """프레임마다 정지 여부. 노브 y 목록을 직전 프레임과 직접 비교한다(빠른 스크롤에서 누적 오프셋이 멈춰 보이는 문제 회피).
    정지 = 노브 2개 이상이 짝을 찾고, 짝 거리 중앙값 <= 0.01H 이며 60% 이상이 0.01H 안."""
    thr = 0.01 * H; prev = None; out = {}
    for f, kc in fr.knob_cys.items():
        cur = np.array(ast.literal_eval(kc)) if isinstance(kc, str) else np.array([])
        if prev is None or len(cur) < 2 or len(prev) < 2:
            out[f] = prev is not None and len(cur) == 0 and False
        else:
            d = np.array([np.min(np.abs(prev - c)) for c in cur])
            out[f] = bool(np.median(d) <= thr and (d <= thr).mean() >= 0.6)
        prev = cur if len(cur) else prev
    return pd.Series(out)


def still_runs(still: pd.Series, t: pd.Series, min_s: float = 0.1):
    f = still.index.values; v = still.values
    runs, i = [], 0
    while i < len(f):
        if v[i]:
            j = i
            while j + 1 < len(f) and v[j + 1]:
                j += 1
            if t[f[j]] - t[f[i]] >= min_s:
                runs.append((int(f[i]), int(f[j])))
            i = j + 1
        else:
            i += 1
    mv = np.where(~v[1:])[0]
    first_move = int(f[mv[0] + 1]) if len(mv) else None
    return runs, first_move


def verify_toggle(b: pd.DataFrame, cf: int, jf: int, cy: float, to_on: bool, xmid: float, fps: float) -> bool:
    """같은 화면 y(±6px)에서 전환 전 상태 → 후 상태가 실제로 관찰되는지(행 추적 오류로 생긴 가짜 전환 제거)."""
    k = b[(b.kind == "knob") & ((b.cy - cy).abs() <= 6)]
    # 빠른 연속 탭을 위해 전환 바로 앞 3샘플·바로 뒤 3샘플만 본다
    bef = k[(k.frame >= cf - int(0.25 * fps)) & (k.frame < cf)].sort_values("frame").tail(3)
    aft = k[(k.frame > jf + 1) & (k.frame <= jf + int(0.2 * fps))].sort_values("frame").head(3)
    if len(bef) < 2 or len(aft) < 2:
        return False
    return bool(((bef.cx > xmid) != to_on).all() and ((aft.cx > xmid) == to_on).all())


def change_frame(b: pd.DataFrame, f: int, cy: float, H: float, xlo: float, xhi: float, fps: float):
    """전환 판정 프레임 f 이전에서 대상 노브가 처음 변한 프레임."""
    w0 = b[(b.frame >= f - int(0.6 * fps)) & (b.frame <= f) & (b.cx > xlo - 40) & (b.cx < xhi + 40)
           & ((b.cy - cy).abs() < 0.2 * H) & (b.kind.isin(["knob", "knob_clipped", "anomaly"]))]
    if w0.empty:
        return f
    g = w0.loc[w0.groupby("frame").apply(lambda x: (x.cy - cy).abs().idxmin(), include_groups=False)].set_index("frame")
    rest = g[g.index <= f - int(0.3 * fps)]
    if rest.empty:
        return f
    rcx, rw = rest.cx.median(), rest.w.median()
    moved = g[(g.index > f - int(0.3 * fps)) & (((g.cx - rcx).abs() > 6) | ((g.w - rw).abs() > 6))]
    return int(moved.index.min()) if len(moved) else f


def analyze(d: Path, name: str) -> pd.DataFrame:
    s = json.loads((d / "summary.json").read_text()); m = s["knob_model"]; scale = s["scale_px_per_pt"]
    H, fps = m["row_pitch"], s["meta"]["fps"]
    b = pd.read_csv(d / "blobs.csv"); ev = pd.read_csv(d / "events.csv")
    fr = pd.read_csv(d / "frames.csv").set_index("frame"); t = fr.t
    tg = pd.read_csv(d / "toggles.csv").sort_values("frame")
    still = frame_still(fr, H)
    runs, first_move = still_runs(still, t)
    xmid = (m["x_min"] + m["x_max"]) / 2
    ab = ev[ev.label == "abnormal"]
    white = b[b.kind.isin(["knob", "knob_clipped", "anomaly", "ui_static"])]
    rows = []
    for x in tg.itertuples():
        cf = change_frame(b, int(x.frame), x.cy_px, H, m["x_min"], m["x_max"], fps)
        ok = verify_toggle(b, cf, int(x.frame), x.cy_px, bool(x.to_on), xmid, fps)
        run = next((r for r in runs if r[0] <= cf <= r[1]), None)
        if first_move is None or cf < first_move:
            stop, zone = None, "no_scroll"
        elif run is not None:
            stop, zone = run[0], "still"
        else:
            nxt = next((r for r in runs if r[0] > cf), None)
            stop, zone = (nxt[0] if nxt else None), "moving"
        if zone == "still" and stop is not None and stop <= (first_move or 0):
            zone = "no_scroll"          # 첫 움직임 이전부터 이어진 정지 = 스크롤 뒤가 아님
            stop = None
        delta = float(t[cf] - t[stop]) if stop is not None else np.nan
        kc = sorted(ast.literal_eval(fr.loc[cf, "knob_cys"])) if isinstance(fr.loc[cf, "knob_cys"], str) else []
        half = 36.0   # 노브 높이(72px)의 절반: 노브 전체가 헤더 밑·탭 바 위에 있어야 '완전 노출'
        vis = [c for c in kc if c - half >= HEADER_BOTTOM_PX and c + half <= TABBAR_TOP_PX]
        Y0, Y1 = (vis[0], vis[-1]) if vis else (np.nan, np.nan)
        win = ab[(ab.start_frame >= cf - 3) & (ab.start_frame <= cf + int(0.5 * fps))]
        win = win[(win.cy_first < HEADER_PX) | (win.cy_first > FOOTER_PX)]
        keep, pre = [], 0
        for e in win.itertuples():
            prior = white[(white.frame >= e.start_frame - int(0.25 * fps)) & (white.frame < e.start_frame)
                          & ((white.cx - e.cx_mean).abs() <= 20) & ((white.cy - e.cy_first).abs() <= 0.1 * H)]
            if len(prior):
                pre += 1
            else:
                keep.append(e)
        r = dict(video=name, change_t=round(float(t[cf]), 3), change_frame=cf, judge_frame=int(x.frame),
                 row=int(x.row), to_on=bool(x.to_on), target_cy_pt=round(x.cy_px / scale, 1),
                 zone=zone, stop_t=round(float(t[stop]), 3) if stop is not None else np.nan,
                 delta_s=round(delta, 3) if delta == delta else np.nan,
                 verified=ok, H_px=H, Y0_px=Y0, Y1_px=Y1, n_preexisting=pre, ghost=len(keep) > 0)
        if keep:
            e = min(keep, key=lambda e: e.start_frame)
            gy = e.cy_first
            cand = {"up1": Y0 - H, "up2": Y0 - 2 * H, "down1": Y1 + H, "down2": Y1 + 2 * H}
            k, v = min(cand.items(), key=lambda kv: abs(gy - kv[1]))
            r.update(ghost_type="long" if e.n_frames >= LONG_FRAMES else "short",
                     ghost_list_moving=not bool(still.get(int(e.start_frame), True)),
                     ghost_t=round(e.start_t, 3), ghost_y_px=round(gy, 1), ghost_x_px=round(e.cx_mean, 1),
                     ghost_frames=int(e.n_frames), ghost_clip=bool(e.clipped_any),
                     side="up" if gy < HEADER_PX else "down",
                     rel_top_H=round((Y0 - gy) / H, 2), rel_bottom_H=round((gy - Y1) / H, 2),
                     cand=k if abs(gy - v) <= 0.25 * H else "other", cand_dev_H=round((gy - v) / H, 2))
        rows.append(r)
    df = pd.DataFrame(rows)
    df = df[df.verified].drop(columns="verified").sort_values("change_frame").reset_index(drop=True)
    gcols = [c for c in df.columns if c.startswith("ghost_") or c in ("side", "rel_top_H", "rel_bottom_H", "cand", "cand_dev_H")]
    if "ghost_t" in df:
        for gt, idx in df[df.ghost].groupby("ghost_t").groups.items():   # 같은 흰 객체가 여러 전환에 걸리면 가장 늦게 시작한(가장 가까운 앞) 전환에만
            idx = list(idx); keepi = max(idx, key=lambda i: df.change_frame[i])
            for i in idx:
                if i != keepi:
                    df.loc[i, "ghost"] = False; df.loc[i, gcols] = np.nan
    # tap_order: 같은 정지 구간(stop_t) 안의 순번
    df["tap_order"] = 0
    st = df.zone == "still"
    df.loc[st, "tap_order"] = df[st].groupby("stop_t").cumcount() + 1
    return df


BINS = [(-99, 0, "<0 스크롤 중"), (0, 0.5, "0–0.5"), (0.5, 2.0, "0.5–2"), (2.0, 3.0, "2–3"), (3.0, 999, ">3")]


def summarize(df: pd.DataFrame, title: str) -> str:
    out = [f"### {title}", "", "| 실측 지연(s) | 흰 객체/전환 | 비율 | Wilson 95% |", "|---|---:|---:|---:|"]
    for lo, hi, lab in BINS:
        sub = df[(df.delta_s > lo) & (df.delta_s <= hi)]
        k, n = int(sub.ghost.sum()), len(sub)
        lo_, hi_ = wilson(k, n)
        out.append(f"| {lab} | {k}/{n} | {100*k/n:.1f}% | {100*lo_:.1f}–{100*hi_:.1f}% |" if n else f"| {lab} | 0/0 | – | – |")
    ns = df[df.delta_s.isna()]
    out.append(f"| 기준 없음(no_scroll 등) | {int(ns.ghost.sum())}/{len(ns)} | | |")
    out.append("")
    return "\n".join(out)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("detdir"); ap.add_argument("--name", default="")
    a = ap.parse_args(); d = Path(a.detdir)
    df = analyze(d, a.name or d.name)
    df.to_csv(d / "delay_v2.csv", index=False)
    pd.set_option("display.width", 250); pd.set_option("display.max_columns", 40)
    print(summarize(df, f"{d.name} 전체 전환"))
    print(summarize(df[df.tap_order <= 1], f"{d.name} 첫 탭(+스크롤 중·기준 없음)"))
    if "ghost_type" in df:
        print(summarize(df.assign(ghost=df.ghost & (df.ghost_type == "long")), f"{d.name} long 유형(10프레임 이상)만"))
    g = df[df.ghost]
    if g.empty:
        print("흰 객체 없음")
    else:
      print(g[["ghost_type", "ghost_list_moving", "change_t", "delta_s", "zone", "tap_order", "to_on", "target_cy_pt", "Y0_px", "Y1_px",
             "ghost_y_px", "ghost_x_px", "ghost_frames", "side", "rel_top_H", "rel_bottom_H", "cand", "cand_dev_H"]].to_string(index=False))
    print(summarize(df.assign(ghost=df.ghost & ((df["ghost_frames"].fillna(0) if "ghost_frames" in df else 0) >= 3)), f"{d.name} 민감도: 3프레임(0.05s) 이상 지속한 흰 객체만"))
    print("preexisting 로 제외한 이벤트 수:", int(df.n_preexisting.sum()))
