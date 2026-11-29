#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 3 ] || [ "$2" != "--" ]; then
  echo "Usage: run_android_emulator_test.sh OUTPUT_DIR -- COMMAND [ARG...]" >&2
  exit 2
fi

output_dir=$1
shift 2
if [ "$#" -eq 0 ]; then
  echo 'COMMAND is required.' >&2
  exit 2
fi

mkdir -p "$output_dir"

start_logcat() {
  adb logcat -b all -v threadtime > "$output_dir/$1" 2>&1 &
  logcat_pid=$!
}

stop_logcat() {
  kill "$logcat_pid" 2>/dev/null || true
  wait "$logcat_pid" 2>/dev/null || true
}

finish() {
  status=$?
  trap - EXIT TERM INT
  stop_logcat
  if [ "$status" -ne 0 ]; then
    timeout 10s adb devices -l > "$output_dir/devices.txt" 2>&1 || true
    timeout 10s adb logcat -b all -d -v threadtime > "$output_dir/logcat-final.txt" 2>&1 || true
    timeout 10s adb shell dumpsys activity activities > "$output_dir/activities.txt" 2>&1 || true
    timeout 10s adb shell pm list packages > "$output_dir/packages.txt" 2>&1 || true
  fi
  exit "$status"
}

wait_for_emulator() {
  local attempt
  for attempt in {1..10}; do
    if flutter devices --machine | grep -E '"id":[[:space:]]*"emulator-5554"' >/dev/null; then
      return 0
    fi
    if [ "$attempt" -lt 10 ]; then
      sleep 2
    fi
  done
  echo 'Flutter did not discover emulator-5554.' >&2
  flutter --verbose devices >&2 || true
  return 1
}

start_logcat logcat-live.txt
trap finish EXIT
trap 'exit 143' TERM
trap 'exit 130' INT

wait_for_emulator
test_log="$output_dir/flutter-test.txt"
if "$@" 2>&1 | tee "$test_log"; then
  exit 0
else
  test_status=$?
fi
if ! grep -Fq 'registerService: (-32000) Service connection disposed' "$test_log"; then
  exit "$test_status"
fi

echo 'The Dart VM service disconnected during startup. Reconnecting the emulator and retrying once.'
stop_logcat
timeout 10s adb reconnect offline
wait_for_emulator
start_logcat logcat-retry.txt
"$@" 2>&1 | tee "$output_dir/flutter-test-retry.txt"
