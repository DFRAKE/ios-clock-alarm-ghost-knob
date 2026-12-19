"""알람 스위치·비정상 흰색 객체 검출기.

원칙
- 특정 시각·좌표를 하드코딩하지 않는다. 정상 스위치 노브의 크기·x 위치·행 간격은
  영상 자체에서 통계(중앙값·최빈값)로 학습한다.
- 1차 통과: 모든 프레임에서 밝은 연결 요소(blob)를 뽑는다.
- 모델 학습: 노브처럼 생긴 blob(원형, 크기 일정, 같은 x 열)의 분포로 정상 노브 모델을 만든다.
- 2차 분류: 각 blob 을 knob / knob_clipped / ui_static / anomaly 로 나눈다.
  ui_static = 노브가 아니면서 같은 위치에 오래(기본 40% 이상 프레임) 있는 것(상태바 글자 등).
- 이벤트: anomaly blob 을 프레임 사이에서 이어 붙여 출현·소멸 시각, 중심, 크기를 기록한다.

좌표: 모두 영상 픽셀(px). pt 변환은 scale_px_per_pt = 영상폭 / 기기 논리폭(pt).
"""
from __future__ import annotations

import argparse
import json
import math
from dataclasses import dataclass, asdict, field
from pathlib import Path

import cv2
import numpy as np
import pandas as pd


@dataclass
class DetectorParams:
    white_threshold: int = 200        # 노브·비정상 객체는 거의 흰색. 시간 글자(회색)는 제외된다
    min_area_frac: float = 2e-5       # 화면 면적 대비 최소 blob 크기
    static_fraction: float = 0.4      # 이 비율 이상 프레임에 같은 위치로 나오면 고정 UI
    static_cell_px: int = 6           # 고정 UI 판정 격자
    knob_size_tol: float = 0.25       # 노브 크기 허용 오차(비율)
    knob_x_tol_frac: float = 0.03     # 노브 열 x 허용 오차(영상폭 비율)
    track_max_dist_frac: float = 0.06 # 이벤트 연결 시 프레임 간 중심 이동 허용(영상폭 비율)
    max_gap_frames: int = 1           # 이벤트 중간에 끊겨도 이어 붙일 프레임 수
    device_width_pt: float = 430.0    # iPhone 15 Plus
    minor_area_frac: float = 0.15     # 노브 외접 사각형 대비 이보다 작으면 minor
    minor_fill: float = 0.45          # 외접 사각형 채움 비율이 이보다 낮으면 minor(가는 획)
    track_min_luma: int = 25          # 다크 모드 검정 배경과 트랙 구분
    min_track_score: float = 0.3      # 노브 모양이어도 트랙이 이보다 약하면 비정상(유령 노브)


@dataclass
class KnobModel:
    w: float
    h: float
    x_center: float
    row_pitch: float | None
    n_samples: int
    mean_luma: float
    x_min: float = 0.0
    x_max: float = 0.0


def extract_blobs(gray: np.ndarray, p: DetectorParams) -> list[dict]:
    h, w = gray.shape
    _, bw = cv2.threshold(gray, p.white_threshold, 255, cv2.THRESH_BINARY)
    n, lab, st, cen = cv2.connectedComponentsWithStats(bw, connectivity=8)
    min_area = max(4, int(p.min_area_frac * w * h))
    out = []
    for i in range(1, n):
        x, y, bw_, bh, area = st[i]
        if area < min_area:
            continue
        mask = lab[y:y + bh, x:x + bw_] == i
        # 트랙(스위치 바탕 알약) 유무: 노브 좌우 바깥 띠에 검정이 아닌 픽셀 비율.
        # 정상 노브는 한쪽 이상에 트랙이 있고, 검정 배경 위 '유령' 객체는 양쪽 모두 비어 있다.
        y1, y2 = y + bh // 4, y + max(bh // 4 + 1, 3 * bh // 4)
        pad0, pad1 = max(1, int(0.15 * bw_)), max(2, int(0.6 * bw_))
        left = gray[y1:y2, max(0, x - pad1):max(0, x - pad0)]
        right = gray[y1:y2, min(w, x + bw_ + pad0):min(w, x + bw_ + pad1)]
        sides = [float((band > p.track_min_luma).mean()) for band in (left, right) if band.size]
        track_score = max(sides) if sides else 0.0
        luma = float(gray[y:y + bh, x:x + bw_][mask].mean())
        fill = area / float(bw_ * bh)
        out.append(dict(x=int(x), y=int(y), w=int(bw_), h=int(bh), area=int(area),
                        cx=float(cen[i][0]), cy=float(cen[i][1]), fill=fill, luma=luma,
                        aspect=bw_ / float(bh), track_score=track_score,
                        touches_top=y == 0, touches_bottom=y + bh >= h))
    return out


def scan_video(path: str | Path, p: DetectorParams, every: int = 1, max_frames: int | None = None):
    cap = cv2.VideoCapture(str(path))
    if not cap.isOpened():
        raise FileNotFoundError(path)
    fps = cap.get(cv2.CAP_PROP_FPS) or 0.0
    rows, idx = [], 0
    size = None
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        if idx % every == 0:
            # 가변 프레임레이트 대비: 컨테이너 타임스탬프를 우선 쓴다
            t = cap.get(cv2.CAP_PROP_POS_MSEC) / 1000.0
            gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
            size = gray.shape[::-1]
            for b in extract_blobs(gray, p):
                b.update(frame=idx, t=t)
                rows.append(b)
        idx += 1
        if max_frames and idx >= max_frames:
            break
    cap.release()
    meta = dict(fps=fps, frames=idx, width=size[0] if size else None, height=size[1] if size else None)
    return pd.DataFrame(rows), meta


def scan_image(path: str | Path, p: DetectorParams):
    img = cv2.imread(str(path))
    if img is None:
        raise FileNotFoundError(path)
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    rows = extract_blobs(gray, p)
    for b in rows:
        b.update(frame=0, t=0.0)
    h, w = gray.shape
    return pd.DataFrame(rows), dict(fps=0.0, frames=1, width=w, height=h)


def fit_knob_model(blobs: pd.DataFrame, width: int, p: DetectorParams) -> KnobModel | None:
    """원형에 가깝고 꽉 찬 blob 중 가장 흔한 크기·x 열을 정상 노브로 본다."""
    c = blobs[(blobs.aspect.between(1.0, 2.0)) & (blobs.fill > 0.6) & (blobs.track_score >= p.min_track_score)
              & ~blobs.touches_top & ~blobs.touches_bottom]
    if len(c) < 3:
        return None
    # x 열: 영상 오른쪽 절반에서 cx 히스토그램 최빈 구간
    bins = np.arange(0, width + 4, 4)
    hist, edges = np.histogram(c.cx, bins=bins)
    x0 = edges[np.argmax(hist)] + 2
    col = c[(c.cx - x0).abs() < max(6, p.knob_x_tol_frac * width)]
    if len(col) < 3:
        return None
    w_med, h_med = float(col.w.median()), float(col.h.median())
    col = col[((col.w - w_med).abs() <= p.knob_size_tol * w_med) & ((col.h - h_med).abs() <= p.knob_size_tol * h_med)]
    # 행 간격: 같은 프레임 안 노브 cy 차이의 중앙값
    diffs = []
    for _, g in col.groupby("frame"):
        ys = np.sort(g.cy.values)
        if len(ys) >= 2:
            diffs.extend(np.diff(ys))
    pitch = float(np.median(diffs)) if diffs else None
    # ON/OFF 노브 위치가 다르고(트랙 안에서 미끄러짐) 애니메이션 중엔 그 사이에 있다.
    # 같은 크기·트랙이 있는 노브의 cx 가 모이는 구간(최빈 열에서 트랙 폭 이내)을 x 범위로 삼는다.
    same = c[((c.w - w_med).abs() <= p.knob_size_tol * w_med) & ((c.h - h_med).abs() <= p.knob_size_tol * h_med)
             & ((c.cx - x0).abs() <= 1.5 * w_med)]
    lo, hi = float(same.cx.quantile(0.01)), float(same.cx.quantile(0.99))
    return KnobModel(w=float(col.w.median()), h=float(col.h.median()), x_center=float(col.cx.median()),
                     row_pitch=pitch, n_samples=int(len(col)), mean_luma=float(col.luma.median()),
                     x_min=lo, x_max=hi)


def classify(blobs: pd.DataFrame, model: KnobModel | None, meta: dict, p: DetectorParams) -> pd.DataFrame:
    if blobs.empty:
        return blobs.assign(kind=[])
    b = blobs.copy()
    W = meta["width"]
    n_frames = max(1, b.frame.nunique()) if meta["frames"] > 1 else 1

    # 고정 UI: 격자 셀 단위로 같은 위치가 많은 프레임에서 반복되는지
    cell = p.static_cell_px
    b["cell"] = (b.cx // cell).astype(int).astype(str) + "_" + (b.cy // cell).astype(int).astype(str) + "_" + (b.w // cell).astype(int).astype(str)
    cell_freq = b.groupby("cell").frame.nunique() / n_frames
    b["static_freq"] = b.cell.map(cell_freq)

    kinds = []
    for r in b.itertuples():
        kind = "anomaly"
        if model is not None:
            tol = max(6, p.knob_x_tol_frac * W)
            in_col = (model.x_min - tol) <= r.cx <= (model.x_max + tol)
            size_ok = (abs(r.w - model.w) <= p.knob_size_tol * model.w and abs(r.h - model.h) <= p.knob_size_tol * model.h)
            if in_col and size_ok:
                kind = "knob" if r.track_score >= p.min_track_score else "anomaly"
            elif in_col and abs(r.w - model.w) <= p.knob_size_tol * model.w and r.h < model.h and (r.touches_top or r.touches_bottom or r.h >= 0.25 * model.h):
                # 노브 열에서 세로만 잘린 것: 화면/목록 경계에 걸린 정상 노브일 수 있다 → 별도 표시
                kind = "knob_clipped" if r.track_score >= p.min_track_score else "anomaly"
        if kind == "anomaly" and model is not None and (r.area < p.minor_area_frac * model.w * model.h or r.fill < p.minor_fill):
            # 노브 대비 너무 작거나 성긴 흰 요소(아이콘 획, 글자 조각). 감사용으로 CSV 에는 남긴다
            kind = "minor"
        if kind == "anomaly" and n_frames > 1 and r.static_freq >= p.static_fraction:
            kind = "ui_static"
        if kind == "anomaly" and n_frames == 1 and model is not None and abs(r.cx - model.x_center) > 0.25 * W:
            # 단일 이미지는 시간 정보가 없어 노브 열에서 먼 흰 요소(상태바 등)를 고정 UI 로 본다
            kind = "ui_static"
        kinds.append(kind)
    b["kind"] = kinds
    if model is not None:
        b["knob_luma_ratio"] = np.where(b.kind == "knob", b.luma / model.mean_luma, np.nan)
        b["row_index"] = np.where(b.kind.isin(["knob", "knob_clipped", "anomaly"]) & bool(model.row_pitch),
                                  np.round((b.cy - b.cy.min()) / (model.row_pitch or 1)), np.nan)
    b["scale_px_per_pt"] = W / p.device_width_pt
    b["cx_pt"] = b.cx / b.scale_px_per_pt
    b["cy_pt"] = b.cy / b.scale_px_per_pt
    # 노브 기준 클리핑 판정(비정상 객체가 원형 노브보다 작게 잘렸는지)
    if model is not None:
        b["clipped"] = (b.kind.isin(["anomaly", "knob_clipped"])) & ((b.h < 0.85 * model.h) | b.touches_top | b.touches_bottom)
    return b


def build_events(b: pd.DataFrame, p: DetectorParams, width: int) -> pd.DataFrame:
    a = b[b.kind == "anomaly"].sort_values(["frame", "cy"])
    if a.empty:
        return pd.DataFrame(columns=["event_id", "start_frame", "end_frame", "start_t", "end_t", "duration_s",
                                     "n_frames", "cx_mean", "cy_mean", "w_max", "h_max", "luma_mean", "clipped_any"])
    max_d = p.track_max_dist_frac * width
    open_ev: list[dict] = []
    done: list[dict] = []
    for fr, g in a.groupby("frame"):
        still = []
        for ev in open_ev:
            if fr - ev["last_frame"] > p.max_gap_frames + 1:
                done.append(ev)
            else:
                still.append(ev)
        open_ev = still
        for r in g.itertuples():
            best, bd = None, max_d
            for ev in open_ev:
                d = math.hypot(r.cx - ev["last_cx"], r.cy - ev["last_cy"])
                if d < bd and ev["last_frame"] != fr:
                    best, bd = ev, d
            if best is None:
                best = dict(rows=[]); open_ev.append(best)
            best["rows"].append(r)
            best["last_frame"], best["last_cx"], best["last_cy"] = fr, r.cx, r.cy
    done.extend(open_ev)
    out = []
    for i, ev in enumerate(sorted(done, key=lambda e: e["rows"][0].frame)):
        rs = ev["rows"]
        out.append(dict(event_id=i, start_frame=rs[0].frame, end_frame=rs[-1].frame,
                        start_t=rs[0].t, end_t=rs[-1].t, duration_s=rs[-1].t - rs[0].t,
                        n_frames=len(rs), cx_mean=float(np.mean([r.cx for r in rs])),
                        cy_mean=float(np.mean([r.cy for r in rs])), cy_first=rs[0].cy, cy_last=rs[-1].cy,
                        w_max=max(r.w for r in rs), h_max=max(r.h for r in rs),
                        luma_mean=float(np.mean([r.luma for r in rs])),
                        clipped_any=bool(any(getattr(r, "clipped", False) for r in rs))))
    return pd.DataFrame(out)


def label_events(ev: pd.DataFrame, b: pd.DataFrame, model: KnobModel | None, simultaneous: int = 3,
                 window_s: float = 0.2) -> pd.DataFrame:
    """이벤트를 정상 UI 변화와 비정상으로 나눈다(좌표·시각 하드코딩 없음).
    - global_transition: 같은 프레임에 비정상 후보가 simultaneous 개 이상 동시에 시작(화면 전체 흐림·전환)
    - switch_transition: 1~2 프레임짜리이고, 그 프레임의 실제 노브 행(y)과 겹침(실제 스위치 전환 애니메이션)
    - abnormal: 나머지
    """
    ev = ev.copy()
    starts = ev.groupby("start_frame").event_id.transform("count")
    labels = []
    for r, n_same in zip(ev.itertuples(), starts):
        lab = "abnormal"
        if n_same >= simultaneous:
            lab = "global_transition"
        elif model is not None and r.n_frames <= 2:
            near = b[(b.frame.between(r.start_frame - 3, r.end_frame + 3)) & (b.kind == "knob")]
            if len(near) and (near.cy - r.cy_mean).abs().min() < 0.6 * model.h:
                lab = "switch_transition"
        labels.append(lab)
    ev["label"] = labels
    # 화면 전체 전환 직후(window_s 이내)에 시작한 이벤트도 같은 전환의 일부로 본다
    g_t = ev.loc[ev.label == "global_transition", "start_t"].unique()
    for i, r in ev.iterrows():
        if r.label == "abnormal" and any(0 <= r.start_t - t <= window_s for t in g_t):
            ev.at[i, "label"] = "global_transition"
    return ev


def frame_summary(b: pd.DataFrame, model: KnobModel | None) -> pd.DataFrame:
    """프레임별 노브 수·위치. 영상 속 실제 스크롤 이동량은 coordinate_tracker 가 이것으로 계산한다."""
    k = b[b.kind == "knob"]
    g = k.groupby("frame")
    s = pd.DataFrame({"t": g.t.first(), "n_knobs": g.size(), "knob_cys": g.cy.apply(lambda v: json.dumps(sorted(round(x, 1) for x in v)))})
    an = b[b.kind == "anomaly"].groupby("frame").size().rename("n_anomaly")
    return s.join(an, how="outer").fillna({"n_anomaly": 0, "n_knobs": 0}).reset_index()


COLORS = {"minor": (90, 90, 90), "knob": (80, 200, 80), "knob_clipped": (0, 200, 255), "ui_static": (140, 140, 140), "anomaly": (0, 0, 255)}


def render_annotated(src: str | Path, dst: str | Path, b: pd.DataFrame, events: pd.DataFrame, scale: float):
    cap = cv2.VideoCapture(str(src))
    fps = cap.get(cv2.CAP_PROP_FPS) or 30
    w, h = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)), int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    out = cv2.VideoWriter(str(dst), cv2.VideoWriter_fourcc(*"mp4v"), fps, (w, h))
    by_frame = {f: g for f, g in b.groupby("frame")}
    normal_frames = set()
    if "label" in events:
        for e in events[events.label != "abnormal"].itertuples():
            normal_frames.update(range(int(e.start_frame), int(e.end_frame) + 1))
    idx = 0
    font_scale = max(0.35, w / 1000)
    while True:
        ok, frame = cap.read()
        if not ok:
            break
        t = cap.get(cv2.CAP_PROP_POS_MSEC) / 1000.0
        g = by_frame.get(idx)
        if g is not None:
            for r in g.itertuples():
                c = COLORS.get(r.kind, (255, 0, 255))
                if r.kind == "anomaly" and idx in normal_frames:
                    c = (0, 165, 255)
                thick = 3 if r.kind == "anomaly" else 1
                cv2.rectangle(frame, (r.x, r.y), (r.x + r.w, r.y + r.h), c, thick)
                if r.kind in ("anomaly", "knob_clipped"):
                    txt = f"{r.kind} ({r.cx:.0f},{r.cy:.0f})px ({r.cx/scale:.0f},{r.cy/scale:.0f})pt {r.w}x{r.h}"
                    cv2.putText(frame, txt, (max(0, r.x - 200), max(12, r.y - 4)), cv2.FONT_HERSHEY_SIMPLEX, font_scale, c, 1, cv2.LINE_AA)
        n_an = 0 if (g is None or idx in normal_frames) else int((g.kind == "anomaly").sum())
        cv2.putText(frame, f"t={t:06.2f}s f={idx} anomaly={n_an}", (8, h - 12), cv2.FONT_HERSHEY_SIMPLEX, font_scale * 1.2,
                    (0, 0, 255) if n_an else (255, 255, 255), 2, cv2.LINE_AA)
        out.write(frame)
        idx += 1
    cap.release(); out.release()


def render_image(src: str | Path, dst: str | Path, b: pd.DataFrame, scale: float):
    img = cv2.imread(str(src))
    fs = max(0.3, img.shape[1] / 1000)
    for r in b.itertuples():
        c = COLORS.get(r.kind, (255, 0, 255))
        cv2.rectangle(img, (r.x, r.y), (r.x + r.w, r.y + r.h), c, 1)
        if r.kind not in ("ui_static", "minor"):
            cv2.putText(img, f"{r.cy:.0f}px L{r.luma:.0f}", (max(0, r.x - 95), r.y + r.h - 2), cv2.FONT_HERSHEY_SIMPLEX, fs, c, 1, cv2.LINE_AA)
    cv2.imwrite(str(dst), img)


def analyze(src: str | Path, outdir: str | Path, p: DetectorParams | None = None, render: bool = True,
            every: int = 1, max_frames: int | None = None) -> dict:
    p = p or DetectorParams()
    src, outdir = Path(src), Path(outdir)
    outdir.mkdir(parents=True, exist_ok=True)
    is_image = src.suffix.lower() in {".png", ".jpg", ".jpeg"}
    blobs, meta = scan_image(src, p) if is_image else scan_video(src, p, every=every, max_frames=max_frames)
    model = fit_knob_model(blobs, meta["width"], p) if not blobs.empty else None
    b = classify(blobs, model, meta, p)
    events = build_events(b, p, meta["width"]) if not is_image else pd.DataFrame()
    scale = meta["width"] / p.device_width_pt
    if not is_image and not events.empty:
        events = label_events(events, b, model)
    b.to_csv(outdir / "blobs.csv", index=False)
    if not is_image:
        events.to_csv(outdir / "events.csv", index=False)
        frame_summary(b, model).to_csv(outdir / "frames.csv", index=False)
    summary = dict(source=str(src), meta=meta, params=asdict(p), scale_px_per_pt=scale,
                   knob_model=asdict(model) if model else None,
                   counts=b.kind.value_counts().to_dict() if not b.empty else {},
                   n_events=int(len(events)),
                   event_labels=events.label.value_counts().to_dict() if "label" in events else {})
    (outdir / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2, default=float))
    if render:
        if is_image:
            render_image(src, outdir / "annotated.png", b, scale)
        else:
            render_annotated(src, outdir / "annotated.mp4", b, events, scale)
    return summary


def main():
    ap = argparse.ArgumentParser(description="알람 스위치·비정상 흰색 객체 검출")
    ap.add_argument("src")
    ap.add_argument("--out", required=True)
    ap.add_argument("--no-render", action="store_true")
    ap.add_argument("--every", type=int, default=1, help="N 프레임마다 분석")
    ap.add_argument("--device-width-pt", type=float, default=430.0)
    ap.add_argument("--white-threshold", type=int, default=200)
    a = ap.parse_args()
    p = DetectorParams(device_width_pt=a.device_width_pt, white_threshold=a.white_threshold)
    s = analyze(a.src, a.out, p, render=not a.no_render, every=a.every)
    print(json.dumps({k: s[k] for k in ("meta", "knob_model", "counts", "n_events")}, ensure_ascii=False, indent=1, default=float))


if __name__ == "__main__":
    main()
