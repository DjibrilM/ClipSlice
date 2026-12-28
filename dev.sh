#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_PID=""

cleanup() {
  if [[ -n "$APP_PID" ]] && kill -0 "$APP_PID" 2>/dev/null; then
    kill "$APP_PID" 2>/dev/null || true
  fi
  exit 0
}
trap cleanup INT TERM EXIT

snapshot() {
  find "$PROJECT_DIR/Sources" "$PROJECT_DIR/Package.swift" -type f -name '*.swift' -print0 \
    | xargs -0 stat -f '%m %N' 2>/dev/null \
    | sort
}

rebuild_and_run() {
  echo ""
  echo "[ClipSlice dev] Building (debug)..."
  if (cd "$PROJECT_DIR" && swift build); then
    if [[ -n "$APP_PID" ]] && kill -0 "$APP_PID" 2>/dev/null; then
      kill "$APP_PID" 2>/dev/null || true
      wait "$APP_PID" 2>/dev/null || true
    fi
    local bin
    bin="$(cd "$PROJECT_DIR" && swift build --show-bin-path)/ClipSlice"
    echo "[ClipSlice dev] Launching $bin"
    "$bin" &
    APP_PID=$!
  else
    echo "[ClipSlice dev] Build failed — waiting for next save..."
  fi
}

LAST_STATE="$(snapshot)"
rebuild_and_run

echo "[ClipSlice dev] Watching Sources/ for changes... (Ctrl+C to stop)"
while true; do
  sleep 1
  CURRENT_STATE="$(snapshot)"
  if [[ "$CURRENT_STATE" != "$LAST_STATE" ]]; then
    LAST_STATE="$CURRENT_STATE"
    rebuild_and_run
  fi
done
