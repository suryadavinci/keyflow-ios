#!/usr/bin/env bash
# On agent stop: wait for an in-flight/debounced build and follow up on failures.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STATE_DIR="$ROOT/.cursor/hooks/state"
STATUS_FILE="$STATE_DIR/last-status.json"
BUILDER="$ROOT/.cursor/hooks/run-build.sh"
WAIT_SECONDS="${KEYFLOW_BUILD_STOP_WAIT_SECONDS:-240}"

mkdir -p "$STATE_DIR"

input="$(cat)"
status_value="$(printf '%s' "$input" | jq -r '.status // "completed"')"

# Only auto-follow when the agent completed normally.
if [[ "$status_value" != "completed" ]]; then
  printf '%s\n' '{}'
  exit 0
fi

# If edits are still dirty / a build is running, wait for the builder to finish.
deadline=$((SECONDS + WAIT_SECONDS))
while (( SECONDS < deadline )); do
  if [[ ! -e "$STATE_DIR/dirty" && ! -d "$STATE_DIR/build.lock" ]]; then
    break
  fi
  # Kick a build if dirty and nothing is running yet.
  if [[ -e "$STATE_DIR/dirty" && ! -d "$STATE_DIR/build.lock" ]]; then
    "$BUILDER" >>"$ROOT/.cursor/hooks/logs/build.log" 2>&1 || true
    break
  fi
  sleep 1
done

# Final attempt if still dirty.
if [[ -e "$STATE_DIR/dirty" && ! -d "$STATE_DIR/build.lock" ]]; then
  "$BUILDER" >>"$ROOT/.cursor/hooks/logs/build.log" 2>&1 || true
fi

if [[ ! -f "$STATUS_FILE" ]]; then
  printf '%s\n' '{}'
  exit 0
fi

reported="$(jq -r '.reported // false' "$STATUS_FILE")"
build_status="$(jq -r '.status // empty' "$STATUS_FILE")"
kind="$(jq -r '.kind // "compile"' "$STATUS_FILE")"

# Only auto-prompt the agent for compile failures, not local toolchain gaps.
if [[ "$reported" == "true" || "$build_status" != "failed" || "$kind" != "compile" ]]; then
  printf '%s\n' '{}'
  exit 0
fi

message="$(jq -r '.message // "KeyFlow build failed."' "$STATUS_FILE")"
errors="$(jq -r '.errors // empty' "$STATUS_FILE")"

followup="The post-edit KeyFlow build failed. ${message}"
if [[ -n "$errors" ]]; then
  followup+=$'\n\nBuild errors:\n'"$errors"
fi
followup+=$'\n\nPlease fix the compile errors and keep the project building.'

jq -n --arg msg "$followup" '{followup_message: $msg}'
jq '.reported = true' "$STATUS_FILE" >"$STATUS_FILE.tmp" && mv "$STATUS_FILE.tmp" "$STATUS_FILE"
exit 0
