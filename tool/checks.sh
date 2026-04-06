#!/usr/bin/env bash
set -euo pipefail

echo "[checks] flutter doctor"
flutter doctor -v || true

echo "[checks] flutter pub get"
flutter pub get

echo "[checks] unit/widget/golden tests"
flutter test

echo "[checks] macOS smoke"
if tool/macos_integration_smoke.sh macos; then
  echo "[checks] smoke OK"
else
  echo "[checks] smoke FAILED" >&2
  exit 1
fi
