"""가설별 G 예측 오차. 입력: coordinate_tracker 의 event_links.csv (단위 pt).

가설 (C, n 은 데이터로 적합)
  A: G = T - C          B: G = T - S + C        C: G = T - n*H (n 정수, 이벤트별 최적)
  D: G = C              E: G = S + Y0 - (r/2)*H  (r = 목록 내 행 번호, Y0 = 스크롤 0 일 때 0번 행 노브 y)
     E 는 '헤더 밑으로 숨은 행(-r/2 번째)의 노브가 보인다'는 관찰 기반 가설. r 이 홀수면 객체 없음을 예측.
잘린(clipped) 이벤트의 G 는 보이는 부분의 중심이라 실제 중심보다 아래로 치우친다(오차 해석 시 주의).
"""
from __future__ import annotations
import argparse, json
from pathlib import Path
import numpy as np
import pandas as pd


def evaluate(lk: pd.DataFrame, H: float, Y0: float) -> pd.DataFrame:
    G, T, S, r = lk.G_pt.values, lk.T_pt.values, lk.S_pt.values, lk.T_row.values
    preds = {}
    C = np.mean(T - G); preds["A: G=T-C"] = (T - C, f"C={C:.2f}")
    C = np.mean(G - (T - S)); preds["B: G=T-S+C"] = (T - S + C, f"C={C:.2f}")
    n = np.round((T - G) / H); preds["C: G=T-nH"] = (T - n * H, f"n={sorted(set(n.astype(int)))}")
    C = np.mean(G); preds["D: G=C"] = (np.full_like(G, C), f"C={C:.2f}")
    preds["E: G=S+Y0-(r/2)H"] = (S + Y0 - (r / 2) * H, f"Y0={Y0:.2f}, 파라미터 적합 없음")
    rows = []
    for name, (p, par) in preds.items():
        e = G - p
        rows.append(dict(model=name, params=par, mae_pt=np.mean(np.abs(e)), max_abs_pt=np.max(np.abs(e)),
                         mae_unclipped_pt=np.mean(np.abs(e[~lk.clipped.values])) if (~lk.clipped).any() else np.nan))
    return pd.DataFrame(rows)


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("detdir"); a = ap.parse_args()
    d = Path(a.detdir)
    s = json.loads((d / "summary.json").read_text()); scale = s["scale_px_per_pt"]
    H = s["knob_model"]["row_pitch"] / scale
    lk = pd.read_csv(d / "event_links.csv").dropna(subset=["T_row"])
    tg = pd.read_csv(d / "toggles.csv")
    Y0 = float(tg[(tg.row == 0)].cy_pt.iloc[0] - tg[(tg.row == 0)].offset_px.iloc[0] / scale) if (tg.row == 0).any() else np.nan
    res = evaluate(lk, H, Y0)
    res.to_csv(d / "hypotheses.csv", index=False)
    # 전환별로 객체가 있었는지(E 의 홀수 행 예측 확인)
    tg["event"] = tg.frame.isin(pd.read_csv(d / "events.csv").query("label=='abnormal'").start_frame)
    tg["E_pred_G_pt"] = np.where(tg.row % 2 == 0, tg.offset_px / scale + Y0 - tg.row / 2 * H, np.nan)
    tg.to_csv(d / "toggles_with_events.csv", index=False)
    pd.set_option("display.width", 200)
    print(f"H={H:.2f}pt  Y0={Y0:.2f}pt  n_events={len(lk)} (탐색용 소표본, 독립 검증 전)")
    print(res.round(2).to_string(index=False))
    print(tg[["row", "t", "to_on", "cy_pt", "offset_px", "event", "E_pred_G_pt"]].round(2).to_string(index=False))


if __name__ == "__main__":
    main()
