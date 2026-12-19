"""흰 객체 역추적: '가려진 행의 실제 노브가 유리 위로 잘못 그려진다' 가설 검사.

각 흰 객체마다
  - 전환 0.3초 전(pre)과 흰 객체가 사라진 뒤(post) 프레임에서, 흰 객체 자리(y±rad) 유리 밑에 비치는
    흐릿한 노브의 x 중심을 찾는다.
  - 흰 객체 x 와 비교한다. 가설이 맞으면 흐릿한 노브 x ≈ 흰 객체 x, 그리고 pre 와 post 가 같다(가려진 행은 안 바뀜).
  - 대조: 흰 객체가 없는 전환에서도 같은 자리를 재서 '흐릿한 노브가 늘 거기 있는지' 본다.
출력: data/processed/backtrack.csv, 요약은 stdout.
"""
import sys, cv2, numpy as np, pandas as pd
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SETS = {
    "rec135253": ("data/processed/finger_135253", "data/raw/original/recording_20261218_135253.MP4"),
    "rec160654": ("data/processed/finger_160654", "data/raw/original/recording_20261218_160654.MP4"),
    "rec231101": ("data/processed/finger_231101", "data/raw/original/recording_20261218_231101.MP4"),
    "usb235100": ("data/raw/runs/finger_usb_2351/det", "data/raw/runs/finger_usb_2351/screen_0.mov"),
    "attached": ("data/raw/runs/20261219_102340_plan/det_0", "data/raw/runs/20261219_102340_plan/screen_0.mov"),
}
OFF_X, ON_X = 1108, 1174


def frame(cap, t):
    cap.set(cv2.CAP_PROP_POS_MSEC, t * 1000)
    ok, img = cap.read()
    return cv2.cvtColor(img, cv2.COLOR_BGR2GRAY).astype(np.float32) if ok else None


def faint_knob(g, y, rad=24, x0=1030, x1=1250):
    """y 줄 근처에서 가로 밝기 윤곽의 봉우리 x 와 대비(봉우리-중앙값)."""
    if g is None:
        return np.nan, np.nan
    h, w = g.shape
    s = w / 1290.0
    ya, yb = int(max(0, (y - rad) * s)), int(min(h, (y + rad) * s))
    xa, xb = int(x0 * s), int(x1 * s)
    prof = g[ya:yb, xa:xb].mean(0)
    k = max(3, int(31 * s)) | 1
    prof = cv2.GaussianBlur(prof.reshape(1, -1), (k, 1), 0).ravel()
    i = int(prof.argmax())
    return (xa + i) / s, float(prof.max() - np.median(prof))


rows = []
for name, (det, vid) in SETS.items():
    d = pd.read_csv(ROOT / det / "delay_v2.csv")
    cap = cv2.VideoCapture(str(ROOT / vid))
    ghosts = d[d.ghost == True]
    # 대조: 같은 데이터셋, 흰 객체 없는 전환 중 정지 상태(still) 표본, 흰 객체 y 의 대표값으로
    ref_y = ghosts.ghost_y_px.median() if len(ghosts) else 276
    ctrl = d[(d.ghost != True)].sample(min(len(d[d.ghost != True]), max(10, len(ghosts))), random_state=0)
    for kind, sub in (("ghost", ghosts), ("ctrl", ctrl)):
        for _, r in sub.iterrows():
            y = r.ghost_y_px if kind == "ghost" else ref_y
            gt = r.ghost_t if kind == "ghost" and not np.isnan(r.ghost_t) else r.change_t
            dur = (r.ghost_frames or 0) / max(cap.get(cv2.CAP_PROP_FPS), 1) if kind == "ghost" else 0
            pre = faint_knob(frame(cap, r.change_t - 0.3), y)
            post = faint_knob(frame(cap, gt + dur + 0.5), y)
            rows.append(dict(set=name, kind=kind, change_t=r.change_t, to_on=r.to_on, target_cy_pt=r.target_cy_pt,
                             y=y, ghost_x=r.ghost_x_px if kind == "ghost" else np.nan,
                             ghost_s=dur, pre_x=pre[0], pre_c=pre[1], post_x=post[0], post_c=post[1]))
df = pd.DataFrame(rows)
out = ROOT / "data/processed/backtrack.csv"
df.to_csv(out, index=False)

g = df[df.kind == "ghost"].copy()
g["d_pre"] = (g.pre_x - g.ghost_x).abs()
g["d_post"] = (g.post_x - g.ghost_x).abs()
g["ghost_state"] = np.where((g.ghost_x - OFF_X).abs() < (g.ghost_x - ON_X).abs(), "OFF", "ON")
g["target_new"] = np.where(g.to_on, "ON", "OFF")
print(f"흰 객체 {len(g)}건  (저장 {out.relative_to(ROOT)})")
print("흐릿한 노브(pre) 와 흰 객체 x 차이 px: 중앙값 %.1f, 20px 이내 %d/%d" % (g.d_pre.median(), (g.d_pre <= 20).sum(), len(g)))
print("흐릿한 노브(post) 와 흰 객체 x 차이 px: 중앙값 %.1f, 20px 이내 %d/%d" % (g.d_post.median(), (g.d_post <= 20).sum(), len(g)))
print("pre 대비 중앙값 %.1f / 대조 전환 같은 자리 대비 중앙값 %.1f" % (g.pre_c.median(), df[df.kind == "ctrl"].pre_c.median()))
print("흰 객체 상태 × 누른 행의 새 상태:")
print(pd.crosstab(g.ghost_state, g.target_new))
print("흰 객체 지속(s) 데이터셋별 중앙값:")
print(g.groupby("set").ghost_s.median().round(3).to_string())
print(g[["set", "change_t", "y", "ghost_x", "pre_x", "post_x", "pre_c", "ghost_state", "target_new"]].round(1).to_string(index=False))
