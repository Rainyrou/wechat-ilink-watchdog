#!/usr/bin/env bash
set -uo pipefail
export ILINK_DATA_DIR="$HOME/wechat-data"
export ILINK_HOOK_STATE_DIR="$HOME/wechat-state"
export ILINK_CLIENT="$HOME/wechat-bridge/ilink.py"
export PATH="$HOME/wechat-bridge/.venv/bin:$PATH"
# Supervisor keep-alive (2026-12-30): the daemon supervisor is a plain
# shell loop with no systemd unit (proxy auth must not land in a unit
# file), so nothing relaunched it after a VM replacement and the bridge
# silently fell back to slow hook polling. This wrapper runs every ~5s
# in an env already proven able to poll, so it ensures the supervisor
# is alive; the supervisor's own flock makes a double launch harmless.
# Output must not pollute the hook protocol on stdout.
if ! pgrep -f "$HOME/workspace/scripts/ilink_daemon_supervisor\\.sh" >/dev/null 2>&1; then
  setsid nohup bash "$HOME/workspace/scripts/ilink_daemon_supervisor.sh" \
    >>"$HOME/wechat-state/ilink-daemon-stdout.log" 2>&1 </dev/null &
fi
bash "$HOME/wechat-bridge/examples/muse-hook/ilink-watch.sh"
rc=$?
# Quota anchor at landing time, not worker-claim time: if a batch is
# sitting in pending, record its mtime + first message_id now. The
# anchor script is monotonic by message_id, so repeat polls and the
# worker's own fallback call are harmless no-ops. Output must not
# pollute the hook protocol on stdout.
PENDING="$HOME/wechat-state/ilink-pending.json"
if [ -s "$PENDING" ]; then
  MID=$(jq -r '.msgs[0].message_id // empty' "$PENDING" 2>/dev/null || true)
  if [ -n "${MID:-}" ]; then
    python3 "$HOME/workspace/scripts/wechat_inbound_anchor.py" "$PENDING" "$MID" >/dev/null 2>&1 || true
  fi
fi
exit $rc
