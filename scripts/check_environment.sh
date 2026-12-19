#!/usr/bin/env bash
# Phase 0 환경 조사. 읽기 전용: 아무 설정도 바꾸지 않는다.
# 결과는 data/processed/environment_<timestamp>.txt 에 저장하고 요약만 출력한다.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/data/processed/environment_$(date +%Y%m%d_%H%M%S).txt"
mkdir -p "$(dirname "$OUT")"

section() { echo; echo "=== $1"; }
{
  section "macOS"; sw_vers; uname -m; sysctl -n machdep.cpu.brand_string
  section "Xcode"; xcode-select -p; xcodebuild -version 2>&1 | head -2
  section "Simulator runtimes"; xcrun simctl list runtimes 2>&1 | grep iOS
  section "Physical devices (devicectl)"
  xcrun devicectl list devices 2>&1 | grep -v simulated
  section "Physical devices (xctrace)"
  xcrun xctrace list devices 2>&1 | sed -n '/== Devices ==/,/== Simulators ==/p'
  section "Code signing identities (team IDs only)"
  security find-identity -v -p codesigning 2>&1 | sed -E 's/"[^"]*\(([A-Z0-9]{10})\)"/"<identity> (team \1)"/'
  section "Python venv"
  if [ -x "$ROOT/.venv/bin/python" ]; then
    "$ROOT/.venv/bin/python" - <<'PY'
import sys, importlib
print(sys.version.split()[0])
for m in ["cv2","numpy","pandas","scipy","statsmodels","matplotlib","seaborn","yaml"]:
    try:
        mod = importlib.import_module(m); print(f"{m:12s} {getattr(mod,'__version__','?')}")
    except Exception as e:
        print(f"{m:12s} MISSING ({e.__class__.__name__})")
PY
  else echo ".venv 없음: scripts/setup.sh 실행 필요"; fi
  section "Media tools"; for t in ffmpeg ffprobe; do printf '%s: ' "$t"; command -v "$t" || echo missing; done
} > "$OUT" 2>&1

echo "전체 결과: $OUT"
xcodebuild -version 2>/dev/null | head -1
if xcrun devicectl list devices 2>/dev/null | grep -v simulated | grep -qiE "iphone"; then
  echo "실기기: devicectl 목록에 있음 (상태는 파일 확인)"
else
  echo "실기기: 감지 안 됨 (USB 연결·잠금 해제·'이 컴퓨터 신뢰' 확인)"
fi
