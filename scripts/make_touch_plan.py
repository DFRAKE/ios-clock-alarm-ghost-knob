"""터치 방식 실험(E-TOUCH) 계획 JSON 생성. 손가락 탭과 자동 탭의 차이를 찾는다.
시행 = 대상 QA 행을 화면 y 에 정렬 → wait → 지정 방식으로 ON → wait → 같은 방식으로 OFF.
방식: tap(기존 요소 tap) / press(dur 초 누름) / slide(dur 초 누른 채 4pt 밀기)
사용: python scripts/make_touch_plan.py --out PLAN.json [--reps N] [--ys 230,400,570,740] [--labels QA_TEST_04,...] [--seed 0]"""
import argparse, json, random
MODES = [("tap", 0.0), ("press", 0.08), ("press", 0.15), ("press", 0.3), ("press", 0.6), ("slide", 0.1)]
ap = argparse.ArgumentParser()
ap.add_argument("--out", required=True); ap.add_argument("--reps", type=int, default=1)
ap.add_argument("--ys", default="400"); ap.add_argument("--labels", default="QA_TEST_04")
ap.add_argument("--pre", type=float, default=1.0); ap.add_argument("--seed", type=int, default=0)
ap.add_argument("--modes", default="", help="예: tap:0,press:0.15")
a = ap.parse_args()
modes = [(m.split(":")[0], float(m.split(":")[1])) for m in a.modes.split(",")] if a.modes else MODES
ys = [float(y) for y in a.ys.split(",")]; labels = a.labels.split(",")
cells = [(m, d, y, l) for (m, d) in modes for y in ys for l in labels] * a.reps
random.Random(a.seed).shuffle(cells)
trials = []
for i, (m, d, y, l) in enumerate(cells):
    trials.append({"id": f"T-{i:04d}", "cond": f"{m}_{d}_y{int(y)}_{l}", "steps": [
        {"op": "align", "label": l, "y": y}, {"op": "wait", "s": a.pre},
        {"op": "press_toggle", "label": l, "mode": m, "s": d}, {"op": "wait", "s": 1.5},
        {"op": "press_toggle", "label": l, "mode": m, "s": d}, {"op": "wait", "s": 1.0}]})
json.dump({"experiment": "E_TOUCH", "seed": a.seed, "trials": trials}, open(a.out, "w"), ensure_ascii=False, indent=1)
print(f"{len(trials)} 시행, 전환 {2*len(trials)}건 → {a.out}")
