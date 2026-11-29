#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
patch_file="$script_dir/flutter_ios_simulator_log_stream.patch"

if ! git -C "$FLUTTER_ROOT" apply --reverse --check "$patch_file" 2>/dev/null; then
  git -C "$FLUTTER_ROOT" apply "$patch_file"
  rm -f "$FLUTTER_ROOT/bin/cache/flutter_tools.stamp"
fi
