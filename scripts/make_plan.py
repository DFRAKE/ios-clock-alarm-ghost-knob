"""실험 계획 JSON 생성. 기본은 파일럿(30회): 스크롤 거리 × 대상 알람, 매 시행 ON→OFF 두 번 토글로 원상 유지.

E01~E08 세부 설계는 핸드오프 문서를 받은 뒤 config/experiments.yaml 의 plans 에 옮겨 적는다.
"""
from __future__ import annotations
import argparse, json, random
from pathlib import Path
import yaml

ROOT = Path(__file__).resolve().parents[1]


def pilot(labels: list[str], n: int, scrolls: list[float], wait_s: float, seed: int) -> dict:
    rnd = random.Random(seed)
    combos = [(s, l) for s in scrolls for l in labels]
    trials = []
    for i in range(n):
        s, label = combos[i % len(combos)]
        trials.append({"id": f"P-{i:04d}", "steps": [
            {"op": "top"}, {"op": "scroll", "pt": s}, {"op": "snapshot"},
            {"op": "toggle", "label": label}, {"op": "wait", "s": wait_s},
            {"op": "toggle", "label": label}, {"op": "wait", "s": wait_s}]})
    rnd.shuffle(trials)          # 순서 효과를 줄이려고 섞는다(seed 고정으로 재현 가능)
    return {"experiment": "PILOT", "seed": seed, "trials": trials}


def main():
    cfg = yaml.safe_load((ROOT / "config/experiments.yaml").read_text())
    ap = argparse.ArgumentParser()
    ap.add_argument("--labels", required=True, help="쉼표로 구분한 테스트 알람 레이블(QA_TEST 포함)")
    ap.add_argument("--scrolls", default="0,40,80,120,160")
    ap.add_argument("--n", type=int, default=cfg["pilot"]["trials"])
    ap.add_argument("--wait", type=float, default=1.5)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out", default=str(ROOT / "data/raw/plans/pilot.json"))
    a = ap.parse_args()
    labels = [l.strip() for l in a.labels.split(",") if l.strip()]
    marker = cfg["safety"]["test_alarm_marker"]
    bad = [l for l in labels if marker not in l]
    if bad:
        raise SystemExit(f"표식 '{marker}' 이 없는 레이블은 계획에 넣을 수 없음: {bad}")
    plan = pilot(labels, a.n, [float(x) for x in a.scrolls.split(",")], a.wait, a.seed)
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    Path(a.out).write_text(json.dumps(plan, ensure_ascii=False, indent=1))
    print(f"{len(plan['trials'])}회 계획 → {a.out}")


if __name__ == "__main__":
    main()
