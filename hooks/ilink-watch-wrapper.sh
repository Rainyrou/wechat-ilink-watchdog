#!/usr/bin/env bash
set -euo pipefail
export ILINK_DATA_DIR="$HOME/wechat-data"
export ILINK_HOOK_STATE_DIR="$HOME/wechat-state"
export ILINK_CLIENT="$HOME/wechat-bridge/ilink.py"
export PATH="$HOME/wechat-bridge/.venv/bin:$PATH"
exec bash "$HOME/wechat-bridge/examples/muse-hook/ilink-watch.sh"
