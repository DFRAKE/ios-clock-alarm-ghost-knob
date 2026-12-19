#!/usr/bin/env bash
# E-TOUCH 장시간 실행: 계획 파일 여러 개를 차례로 돌리고, 끊기면 --resume 으로 최대 3번 다시 붙는다. 끝나면 분석까지.
#   scripts/touch_campaign.sh PLAN1.json [PLAN2.json ...]
# 결과: data/raw/runs/<시각>_plan/touch_summary.md, data/raw/runs/campaign_<시각>.log
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CLOG="$ROOT/data/raw/runs/campaign_$(date +%Y%m%d_%H%M%S).log"
for PLAN in "$@"; do
  echo "== $(date +%T) 시작 $PLAN" | tee -a "$CLOG"
  BEFORE="$(ls -d "$ROOT"/data/raw/runs/*_plan 2>/dev/null | sort | tail -1)"
  "$ROOT/scripts/run_experiment.sh" plan "$PLAN" >> "$CLOG" 2>&1; CODE=$?
  RUN="$(ls -d "$ROOT"/data/raw/runs/*_plan | sort | tail -1)"
  [ "$RUN" = "$BEFORE" ] && { echo "실행 폴더를 못 찾음" | tee -a "$CLOG"; continue; }
  TRY=0
  while [ $CODE -ne 0 ] && [ $TRY -lt 3 ]; do
    # 안전 정지(다른 알람 변화·편집 화면)는 재개하지 않는다
    if grep -q -E '"event": ?"(unexpected_change|edit_sheet_opened|safety_other_changed)"' "$RUN"/xcodebuild_*.log; then
      echo "안전 정지 감지 — 재개하지 않음" | tee -a "$CLOG"; break; fi
    TRY=$((TRY+1)); echo "== $(date +%T) 재개 $TRY ($RUN)" | tee -a "$CLOG"; sleep 20
    "$ROOT/scripts/run_experiment.sh" plan "$PLAN" --resume "$RUN" >> "$CLOG" 2>&1; CODE=$?
  done
  echo "== $(date +%T) 종료 코드 $CODE ($RUN)" | tee -a "$CLOG"
  "$ROOT/.venv/bin/python" -I "$ROOT/analysis/touch_summary.py" "$RUN" >> "$CLOG" 2>&1 || echo "분석 실패" | tee -a "$CLOG"
done
echo "== $(date +%T) 캠페인 끝" | tee -a "$CLOG"
