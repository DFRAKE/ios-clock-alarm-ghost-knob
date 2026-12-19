#!/usr/bin/env bash
# 실기기에서 PoC 또는 실험 계획을 실행한다. LLM 없이 독립 실행.
#
#   scripts/run_experiment.sh poc  [--allow-toggle]
#   scripts/run_experiment.sh plan data/raw/plans/pilot.json [--resume RUN_DIR]
#
# 환경 변수
#   QA_DEVICE   실기기 UDID (없으면 devicectl 목록의 첫 iPhone)
#   QA_TEAM     코드 서명 팀 ID (없으면 키체인의 첫 Apple Development 인증서 팀)
#   QA_BUNDLE_PREFIX  러너 번들 ID 접두어 (기본 config 의 signing.bundle_prefix, 예: com.example.alarmqa)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PY="$ROOT/.venv/bin/python"
MODE="${1:?poc 또는 plan}"; shift || true

ALLOW=0; PLAN=""; RESUME=""
while [ $# -gt 0 ]; do
  case "$1" in
    --allow-toggle) ALLOW=1 ;;
    --resume) RESUME="$2"; shift ;;
    *) PLAN="$1" ;;
  esac; shift
done

DEVICE="${QA_DEVICE:-$(xcrun devicectl list devices 2>/dev/null | grep -v simulated | awk '/iPhone/ {for(i=1;i<=NF;i++) if ($i ~ /^[0-9A-F-]{25,}$/) {print $i; exit}}')}"
[ -n "$DEVICE" ] || { echo "실기기를 찾지 못함: USB 연결·잠금 해제·신뢰 확인 후 다시 실행"; exit 2; }
cfg() { "$PY" -c "import yaml,sys;d=yaml.safe_load(open('$ROOT/config/experiments.yaml'))
for k in sys.argv[1].split('.'): d=d[k]
print(','.join(d) if isinstance(d,list) else d)" "$1"; }
TEAM="${QA_TEAM:-$(cfg signing.team_id)}"
PREFIX="${QA_BUNDLE_PREFIX:-$(cfg signing.bundle_prefix)}"
MARKER="$(cfg safety.test_alarm_marker)"
BUNDLE="$(cfg target_app.bundle_id)"
TABS="$(cfg target_app.alarm_tab_labels)"

RUN="${RESUME:-$ROOT/data/raw/runs/$(date +%Y%m%d_%H%M%S)_$MODE}"
mkdir -p "$RUN"
export TEST_RUNNER_QA_BUNDLE_ID="$BUNDLE" TEST_RUNNER_QA_MARKER="$MARKER" TEST_RUNNER_QA_TAB_LABELS="$TABS"
export TEST_RUNNER_QA_ALLOW_TOGGLE="$ALLOW"

ONLY="${QA_ONLY:-AlarmQAUITests/PoCTests}"
if [ "$MODE" = plan ]; then
  [ -f "$PLAN" ] || { echo "계획 파일 없음: $PLAN"; exit 2; }
  cp "$PLAN" "$RUN/plan.json"
  export TEST_RUNNER_QA_PLAN_B64="$(base64 < "$PLAN" | tr -d '\n')"
  export TEST_RUNNER_QA_ALLOW_TOGGLE=1
  START=0
  [ -f "$RUN/qalog.jsonl" ] && START="$($PY -c "import sys;sys.path.insert(0,'$ROOT/analysis');import parse_qalog as p;from pathlib import Path;print(p.completed_trials(Path('$RUN/qalog.jsonl')))")"
  export TEST_RUNNER_QA_START_TRIAL="$START"
  echo "재개 시작 번호: $START"
  ONLY="AlarmQAUITests/ExperimentTests"
fi

N=$(find "$RUN" -maxdepth 1 -name "xcodebuild_*.log" | wc -l | tr -d " ")
LOG="$RUN/xcodebuild_$N.log"

# iPhone 화면 자동 녹화(QA_RECORD=0 이면 끔). 앱 번들로 실행해야 카메라 권한이 적용된다.
REC_APP="$ROOT/.build/iPhoneRecorder.app"
REC_PID=""
if [ "${QA_RECORD:-1}" = "1" ] && [ -d "$REC_APP" ]; then
  REC_OUT="$RUN/screen_$N.mov"; REC_STOP="$RUN/.stop_rec_$N"; rm -f "$REC_STOP"
  open -W --stdout "$RUN/recorder_$N.log" --stderr "$RUN/recorder_$N.log" "$REC_APP" \
    --args record "$REC_OUT" --stop-file "$REC_STOP" --seconds 3600 &
  REC_PID=$!
  for _ in $(seq 1 30); do grep -q RECORDING_STARTED "$RUN/recorder_$N.log" 2>/dev/null && break; sleep 0.5; done
  grep -q RECORDING_STARTED "$RUN/recorder_$N.log" 2>/dev/null && echo "녹화 시작: $REC_OUT" || echo "경고: 녹화 시작 확인 못 함"
fi
stop_recording() {
  [ -n "$REC_PID" ] || return 0
  touch "$REC_STOP"; wait "$REC_PID" 2>/dev/null || true; REC_PID=""
  grep -E "RECORDING_DONE" "$RUN/recorder_$N.log" | sed 's/^/  /' || true
}
trap stop_recording EXIT
echo "실행: $MODE  기기=$DEVICE  팀=$TEAM  로그=$LOG"
set +e
xcodebuild test \
  -project "$ROOT/automation/XCUITest/AlarmQA.xcodeproj" -scheme AlarmQA \
  -destination "id=$DEVICE" -only-testing:"$ONLY" \
  -derivedDataPath "$ROOT/.build/DerivedData" -resultBundlePath "$RUN/result_$N.xcresult" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$TEAM" QA_BUNDLE_PREFIX="$PREFIX" CODE_SIGN_STYLE=Automatic \
  > "$LOG" 2>&1
CODE=$?
set -e
# 여러 번 재개한 로그를 합쳐 파싱
stop_recording
# 안전망: 토글을 허용한 실행이 끝나면(중단 포함) QA 알람을 전부 OFF 로 만드는 테스트를 따로 한 번 더 돌린다
if [ "$ALLOW" = "1" ] && [ "${QA_SKIP_SAFETY:-0}" != "1" ]; then
  SAFE_LOG="$RUN/safety_off_$N.log"
  QA_SKIP_SAFETY=1 QA_RECORD=0 QA_ONLY=AlarmQAUITests/AlarmSetupTests/testEnsureQAAlarmsOff \
    QA_DEVICE="$DEVICE" "$0" poc --allow-toggle > "$SAFE_LOG" 2>&1 || true
  grep -q "TEST SUCCEEDED" "$SAFE_LOG" && echo "안전망: QA 알람 OFF 확인" || echo "경고: 안전망 실행 실패 — $SAFE_LOG 확인 필요"
fi
cat "$RUN"/xcodebuild_*.log > "$RUN/all.log"
"$PY" "$ROOT/analysis/parse_qalog.py" "$RUN/all.log" --out "$RUN"
grep -E "error:|\*\* TEST (SUCCEEDED|FAILED)|Testing failed" "$LOG" | sort -u | head -15
echo "xcodebuild 종료 코드: $CODE  (전체 로그: $LOG)"
exit $CODE
