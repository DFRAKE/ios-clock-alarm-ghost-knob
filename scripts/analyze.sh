#!/usr/bin/env bash
# 영상(또는 이미지) 분석: scripts/analyze.sh <영상> [출력 폴더]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${1:?영상 경로}"; OUT="${2:-$ROOT/data/processed/$(basename "${SRC%.*}")}"
"$ROOT/.venv/bin/python" "$ROOT/analysis/detector.py" "$SRC" --out "$OUT"
echo "결과: $OUT (blobs.csv, events.csv, frames.csv, summary.json, annotated.*)"
