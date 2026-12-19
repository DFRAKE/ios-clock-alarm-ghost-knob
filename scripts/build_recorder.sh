#!/usr/bin/env bash
# iPhone 화면 녹화기 앱 번들 빌드. 카메라 권한(TCC)이 재빌드 후에도 유지되도록 Apple Development 인증서로 서명한다
# (ad-hoc 서명은 빌드마다 식별자가 바뀌어 권한이 초기화된다).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/.build/iPhoneRecorder.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -O "$ROOT/automation/recorder/main.swift" -o "$APP/Contents/MacOS/iPhoneRecorder"
cp "$ROOT/automation/recorder/Info.plist" "$APP/Contents/Info.plist"
ID="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')"
if [ -n "$ID" ]; then codesign --force --options runtime --entitlements "$ROOT/automation/recorder/recorder.entitlements" --sign "$ID" "$APP"
else echo "경고: Apple Development 인증서 없음 → ad-hoc 서명(재빌드마다 카메라 권한 다시 필요)"; codesign --force --sign - "$APP"; fi
codesign -dr - "$APP" 2>&1 | tail -1
