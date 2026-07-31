#!/usr/bin/env bash
# Schedules a debounced KeyFlow build after agent file edits.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STATE_DIR="$ROOT/.cursor/hooks/state"
LOG_DIR="$ROOT/.cursor/hooks/logs"
BUILDER="$ROOT/.cursor/hooks/run-build.sh"
DEBOUNCE_SECONDS="${KEYFLOW_BUILD_DEBOUNCE_SECONDS:-3}"

mkdir -p "$STATE_DIR" "$LOG_DIR"

input="$(cat)"
file_path="$(printf '%s' "$input" | jq -r '.file_path // empty')"

# Always exit cleanly for the hook runner.
emit_ok() {
  printf '%s\n' '{}'
  exit 0
}

[[ -n "$file_path" ]] || emit_ok

# Only rebuild for source / project files.
case "$file_path" in
  *.swift|*/Package.swift|*/Package.resolved|*project.yml|*.plist|*.metal|*.intentdefinition)
    ;;
  *)
    emit_ok
    ;;
esac

# Ignore edits inside hook machinery / build artifacts.
case "$file_path" in
  */.cursor/hooks/*|*/.build/*|*/DerivedData/*|*/.swiftpm/*|*/KeyFlow.xcodeproj/*)
    emit_ok
    ;;
esac

token="$(date +%s%N)"
printf '%s\n' "$token" >"$STATE_DIR/pending-token"
printf '%s\n' "$file_path" >>"$STATE_DIR/edited-files"
: >"$STATE_DIR/dirty"

# Debounced builder: only the latest scheduled token runs the build.
nohup bash -c "
  sleep '$DEBOUNCE_SECONDS'
  current=\"\$(cat '$STATE_DIR/pending-token' 2>/dev/null || true)\"
  if [[ \"\$current\" != '$token' ]]; then
    exit 0
  fi
  '$BUILDER' >>'$LOG_DIR/build.log' 2>&1
" >/dev/null 2>&1 &

emit_ok
