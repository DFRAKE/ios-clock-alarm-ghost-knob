"""가려진 행의 상태를 '유리 밑으로 비치는 초록빛'으로 추정해 흰 객체 상태(ON/OFF)와 대조한다.
전환 0.3초 전 프레임, 흰 객체 y±25px, x 1060~1240px 에서 초록 정도(G - (R+B)/2 평균)를 잰다.
대조: 같은 데이터셋에서 흰 객체가 없는 전환의 같은 영역."""
import cv2, numpy as np, pandas as pd
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
bt = pd.read_csv(ROOT / "data/processed/backtrack.csv")
SETS = {
    "rec135253": ("data/processed/finger_135253", "data/raw/original/recording_20261218_135253.MP4"),
    "rec160654": ("data/processed/finger_160654", "data/raw/original/recording_20261218_160654.MP4"),
    "rec231101": ("data/processed/finger_231101", "data/raw/original/recording_20261218_231101.MP4"),
    "usb235100": ("data/raw/runs/finger_usb_2351/det", "data/raw/runs/finger_usb_2351/screen_0.mov"),
    "attached": ("data/raw/runs/20261219_102340_plan/det_0", "data/raw/runs/20261219_102340_plan/screen_0.mov"),
}
def green(cap, t, y):
    cap.set(cv2.CAP_PROP_POS_MSEC, t * 1000); ok, img = cap.read()
    if not ok: return np.nan
    s = img.shape[1] / 1290; ya, yb = int(max(0, (y - 25) * s)), int((y + 25) * s)
    roi = img[ya:yb, int(1060 * s):int(1240 * s)].astype(np.float32)
    b, g, r = roi[..., 0], roi[..., 1], roi[..., 2]
    return float(np.percentile(g - (r + b) / 2, 90))
out = []
for name, (_, vid) in SETS.items():
    cap = cv2.VideoCapture(str(ROOT / vid))
    for _, r in bt[bt.set == name].iterrows():
        out.append(dict(r, green_pre=green(cap, r.change_t - 0.3, r.y)))
df = pd.DataFrame(out); df.to_csv(ROOT / "data/processed/backtrack.csv", index=False)
g = df[df.kind == "ghost"].copy()
g["ghost_state"] = np.where((g.ghost_x - 1108).abs() < (g.ghost_x - 1174).abs(), "OFF", "ON")
print(g.groupby("ghost_state").green_pre.describe().round(1))
thr = 8
g["hidden_on"] = g.green_pre > thr
print(f"\n가려진 행 초록빛(>{thr}) × 흰 객체 상태"); print(pd.crosstab(g.hidden_on, g.ghost_state))
print(g[g.ghost_state == "ON"][["set", "change_t", "y", "ghost_x", "green_pre"]].round(1).to_string(index=False))
