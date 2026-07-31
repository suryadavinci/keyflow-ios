#!/usr/bin/env bash
# Runs the KeyFlow iOS build and records status for the stop hook.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
STATE_DIR="$ROOT/.cursor/hooks/state"
LOG_DIR="$ROOT/.cursor/hooks/logs"
LOCK_FILE="$STATE_DIR/build.lock"
STATUS_FILE="$STATE_DIR/last-status.json"
OUTPUT_FILE="$LOG_DIR/last-build.txt"

mkdir -p "$STATE_DIR" "$LOG_DIR"
cd "$ROOT"

# Serialize builds; skip if another build is already running.
if ! mkdir "$LOCK_FILE" 2>/dev/null; then
  echo "[keyflow-build] another build is already running; skipping"
  exit 0
fi
trap 'rmdir "$LOCK_FILE" 2>/dev/null || true' EXIT

rm -f "$STATE_DIR/dirty"
: >"$OUTPUT_FILE"

timestamp="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
echo "[keyflow-build] starting at $timestamp" | tee -a "$OUTPUT_FILE"

destination_from_showdestinations() {
  # Prefer destinations Xcode lists as available for this scheme.
  # Do not fall back to arbitrary simctl UDIDs — mismatched runtimes are rejected.
  local line id name os section="none" prefer_os="${1:-}"
  local best_id="" best_name="" best_os="" best_score=-1
  while IFS= read -r line; do
    if [[ "$line" == *"Available destinations"* ]]; then
      section="available"
      continue
    fi
    if [[ "$line" == *"Ineligible destinations"* ]]; then
      section="ineligible"
      continue
    fi
    [[ "$section" == "available" ]] || continue
    [[ "$line" == *platform:iOS\ Simulator* ]] || continue
    id="$(sed -n 's/.*id:\([^,}]*\).*/\1/p' <<<"$line" | tr -d ' ')"
    name="$(sed -n 's/.*name:\([^,}]*\).*/\1/p' <<<"$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    os="$(sed -n 's/.*OS:\([^,}]*\).*/\1/p' <<<"$line" | tr -d ' ')"

    local score=0
    [[ "$name" == iPhone* ]] && score=$((score + 10))
    if [[ -n "$prefer_os" && "$os" == "$prefer_os"* ]]; then
      score=$((score + 100))
    fi
    # Prefer newer runtimes when parsing dotted versions loosely.
    local major="${os%%.*}"
    [[ "$major" =~ ^[0-9]+$ ]] && score=$((score + major))

    if (( score > best_score )); then
      best_score=$score
      best_id="$id"
      best_name="$name"
      best_os="$os"
    fi
  done

  if [[ -n "$best_id" ]]; then
    printf 'id=%s\n' "$best_id"
    return 0
  fi
  if [[ -n "$best_name" && -n "$best_os" ]]; then
    printf 'platform=iOS Simulator,name=%s,OS=%s\n' "$best_name" "$best_os"
    return 0
  fi
  return 1
}

macos_destination_from_showdestinations() {
  local line section="none"
  while IFS= read -r line; do
    if [[ "$line" == *"Available destinations"* ]]; then
      section="available"
      continue
    fi
    if [[ "$line" == *"Ineligible destinations"* ]]; then
      section="ineligible"
      continue
    fi
    [[ "$section" == "available" ]] || continue
    [[ "$line" == *platform:macOS* ]] || continue
    [[ "$line" == *variant:* ]] && continue
    if [[ "$line" == *arch:arm64* ]]; then
      printf 'platform=macOS,arch=arm64\n'
      return 0
    fi
  done
  printf 'platform=macOS\n'
  return 0
}

write_status() {
  local status="$1"
  local exit_code="$2"
  local message="$3"
  local kind="${4:-compile}"
  local errors
  errors="$(grep -E 'error:|fatal error:|BUILD FAILED' "$OUTPUT_FILE" | tail -n 40 || true)"
  python3 - "$STATUS_FILE" "$status" "$exit_code" "$message" "$errors" "$timestamp" "$kind" <<'PY'
import json, sys
path, status, code, message, errors, ts, kind = sys.argv[1:]
payload = {
    "status": status,
    "exit_code": int(code),
    "message": message,
    "errors": errors,
    "timestamp": ts,
    "kind": kind,
    "reported": False,
}
with open(path, "w", encoding="utf-8") as f:
    json.dump(payload, f)
    f.write("\n")
PY
}

run_xcodebuild() {
  local -a args=("$@")
  echo "[keyflow-build] xcodebuild ${args[*]}" | tee -a "$OUTPUT_FILE"
  set +o pipefail
  xcodebuild "${args[@]}" 2>&1 | tee -a "$OUTPUT_FILE"
  exit_code=${PIPESTATUS[0]}
  set -o pipefail
}

exit_code=1
built=0

# Linux / cloud agents: no Xcode. Build via SwiftPM (Linux package subset).
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "[keyflow-build] xcodebuild not found; using SwiftPM (swift build)" | tee -a "$OUTPUT_FILE"
  export PATH="/opt/swift/usr/bin:${PATH:-}"
  if ! command -v swift >/dev/null 2>&1; then
    echo "[keyflow-build] swift not found on PATH" | tee -a "$OUTPUT_FILE"
    write_status "failed" 127 "Swift toolchain not available. Install via scripts/setup-dev-environment.sh" "environment"
    echo "[keyflow-build] finished status=failed exit=127" | tee -a "$OUTPUT_FILE"
    exit 127
  fi
  set +o pipefail
  swift build 2>&1 | tee -a "$OUTPUT_FILE"
  exit_code=${PIPESTATUS[0]}
  set -o pipefail
  if [[ "$exit_code" -eq 0 ]]; then
    write_status "passed" 0 "KeyFlow SwiftPM build succeeded (Linux)."
    echo "[keyflow-build] finished status=passed" | tee -a "$OUTPUT_FILE"
  else
    write_status "failed" "$exit_code" "KeyFlow SwiftPM build failed. See .cursor/hooks/logs/last-build.txt"
    echo "[keyflow-build] finished status=failed exit=$exit_code" | tee -a "$OUTPUT_FILE"
  fi
  exit "$exit_code"
fi

if command -v xcodegen >/dev/null 2>&1; then
  echo "[keyflow-build] generating Xcode project with XcodeGen" | tee -a "$OUTPUT_FILE"
  if xcodegen generate >>"$OUTPUT_FILE" 2>&1 && [[ -d KeyFlow.xcodeproj ]]; then
    dest_output="$(xcodebuild -showdestinations -project KeyFlow.xcodeproj -scheme KeyFlow 2>/dev/null || true)"
    if destination="$(printf '%s\n' "$dest_output" | destination_from_showdestinations)"; then
      run_xcodebuild build \
        -project KeyFlow.xcodeproj \
        -scheme KeyFlow \
        -destination "$destination" \
        -configuration Debug \
        CODE_SIGNING_ALLOWED=NO
      built=1
    else
      # Generic simulator destination still compiles for iOS even when no booted sim is listed.
      echo "[keyflow-build] no concrete iOS Simulator; trying generic/platform=iOS Simulator" | tee -a "$OUTPUT_FILE"
      run_xcodebuild build \
        -project KeyFlow.xcodeproj \
        -scheme KeyFlow \
        -destination 'generic/platform=iOS Simulator' \
        -configuration Debug \
        CODE_SIGNING_ALLOWED=NO
      if [[ "$exit_code" -eq 0 ]]; then
        built=1
      else
        echo "[keyflow-build] generic iOS Simulator failed; trying SwiftPM workspace" | tee -a "$OUTPUT_FILE"
      fi
    fi
  else
    echo "[keyflow-build] xcodegen failed; falling back to SwiftPM workspace" | tee -a "$OUTPUT_FILE"
  fi
else
  echo "[keyflow-build] xcodegen not installed; falling back to SwiftPM workspace" | tee -a "$OUTPUT_FILE"
fi

if [[ "$built" -eq 0 ]]; then
  workspace=".swiftpm/xcode/package.xcworkspace"
  scheme="KeyFlow-Package"
  dest_output="$(xcodebuild -showdestinations -workspace "$workspace" -scheme "$scheme" 2>/dev/null || true)"
  destination="$(printf '%s\n' "$dest_output" | destination_from_showdestinations || true)"

  if [[ -z "${destination:-}" ]]; then
    # Package libraries also support macOS; use it when the iOS platform/runtime is unavailable.
    destination="$(printf '%s\n' "$dest_output" | macos_destination_from_showdestinations)"
    echo "[keyflow-build] no iOS Simulator destination; falling back to $destination" | tee -a "$OUTPUT_FILE"
  fi

  run_xcodebuild build \
    -workspace "$workspace" \
    -scheme "$scheme" \
    -destination "$destination" \
    -configuration Debug \
    CODE_SIGNING_ALLOWED=NO
  built=1
fi

if [[ "$exit_code" -eq 0 ]]; then
  write_status "passed" 0 "KeyFlow build succeeded."
  echo "[keyflow-build] finished status=passed" | tee -a "$OUTPUT_FILE"
else
  write_status "failed" "$exit_code" "KeyFlow build failed. See .cursor/hooks/logs/last-build.txt"
  echo "[keyflow-build] finished status=failed exit=$exit_code" | tee -a "$OUTPUT_FILE"
fi

exit "$exit_code"
