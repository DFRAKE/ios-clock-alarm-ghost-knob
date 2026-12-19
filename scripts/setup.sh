#!/usr/bin/env bash
# 프로젝트 전용 Python 가상환경을 만든다. 시스템 Python·Xcode 설정은 바꾸지 않는다.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PYBIN="${PYBIN:-$(command -v python3.13 || command -v python3)}"
[ -d "$ROOT/.venv" ] || "$PYBIN" -m venv "$ROOT/.venv"
"$ROOT/.venv/bin/pip" install -q --upgrade pip
"$ROOT/.venv/bin/pip" install -q -r "$ROOT/requirements.txt"
"$ROOT/.venv/bin/python" -m pytest -q "$ROOT/tests"
