"""xcodebuild 출력에서 QALOG 줄을 뽑아 JSONL 과 CSV 로 정리한다."""
from __future__ import annotations
import argparse, json
from pathlib import Path
import pandas as pd


def extract(log_path: Path) -> list[dict]:
    rows = []
    for line in log_path.read_text(errors="replace").splitlines():
        i = line.find("QALOG {")
        if i < 0:
            continue
        try:
            rows.append(json.loads(line[i + 6:]))
        except json.JSONDecodeError:
            rows.append({"event": "unparsable", "raw": line[i:][:500]})
    # 같은 줄이 콘솔에 두 번 찍히는 경우 제거(run+wall+event 기준)
    seen, out = set(), []
    for r in rows:
        k = (r.get("run"), r.get("wall"), r.get("event"))
        if k not in seen:
            seen.add(k); out.append(r)
    return out


def flatten(rows: list[dict]) -> pd.DataFrame:
    return pd.json_normalize(rows, sep=".")


def completed_trials(jsonl: Path) -> int:
    if not jsonl.exists():
        return 0
    seqs = [json.loads(l)["seq"] for l in jsonl.read_text().splitlines()
            if '"trial_end"' in l and '"status": "ok"' in l.replace('":"', '": "')]
    return max(seqs) + 1 if seqs else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("log"); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    out = Path(a.out); out.mkdir(parents=True, exist_ok=True)
    rows = extract(Path(a.log))
    (out / "qalog.jsonl").write_text("\n".join(json.dumps(r, ensure_ascii=False, sort_keys=True) for r in rows))
    df = flatten(rows)
    if not df.empty:
        df.to_csv(out / "events.csv", index=False)
        for name in ("poc_step", "scroll_end", "toggle_done", "trial_end"):
            sub = df[df.event == name].dropna(axis=1, how="all")
            if not sub.empty:
                sub.to_csv(out / f"{name}.csv", index=False)
    print(f"QALOG {len(rows)}줄 → {out}")
    if not df.empty and "poc_step" in set(df.event):
        for r in df[df.event == "poc_step"].itertuples():
            print(f"  step {int(r.step)} {r.name}: {'OK' if r.ok else 'FAIL'}" + (f" ({getattr(r, 'error', '')})" if not r.ok else ""))


if __name__ == "__main__":
    main()
