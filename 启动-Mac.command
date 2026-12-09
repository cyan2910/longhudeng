#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"

PORT="${PORT:-5174}"

find_node() {
  if command -v node >/dev/null 2>&1; then
    command -v node
    return 0
  fi
  for p in /opt/homebrew/bin/node /usr/local/bin/node; do
    if [ -x "$p" ]; then
      echo "$p"
      return 0
    fi
  done
  return 1
}

find_python3() {
  local candidates=()
  if command -v python3 >/dev/null 2>&1; then
    candidates+=("$(command -v python3)")
  fi
  candidates+=(/opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3)

  for p in "${candidates[@]}"; do
    [ -x "$p" ] || continue
    if [ "$p" = "/usr/bin/python3" ]; then
      # Skip macOS CLT shim when Command Line Tools are not installed
      if ! xcode-select -p >/dev/null 2>&1; then
        continue
      fi
    fi
    if "$p" -c "import sys" >/dev/null 2>&1; then
      echo "$p"
      return 0
    fi
  done
  return 1
}

if NODE_BIN="$(find_node)"; then
  exec "$NODE_BIN" "$DIR/server/server.mjs" "$DIR" "$PORT"
fi

if PY_BIN="$(find_python3)"; then
  exec "$PY_BIN" "$DIR/server/server.py" "$DIR" "$PORT"
fi

if [ -x /usr/bin/ruby ]; then
  exec /usr/bin/ruby "$DIR/server/server.rb" "$DIR" "$PORT"
fi

if command -v ruby >/dev/null 2>&1; then
  exec ruby "$DIR/server/server.rb" "$DIR" "$PORT"
fi

echo "未找到可用的本地服务运行环境（Node.js / Python 3 / Ruby）。"
exit 1
