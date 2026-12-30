#!/usr/bin/env bash
# Keep-alive for the iLink hybrid poll daemon (2026-12-30).
# Daemon runs from shell env because the egress proxy carries auth and
# must not be written into a systemd unit. Hook scripts are read-only
# copies, so this resident loop is the restart mechanism; the watch
# wrapper relaunches this supervisor if it dies (e.g. VM replacement),
# and the hook falls back to polling on its own in the meantime.
#
# Wedged-daemon self-heal (2026-12-30): a daemon that is alive but no
# longer polling holds the driver lock, so the hook can only alert, not
# take over. This loop therefore also watches the daemon heartbeat:
# stale heartbeat + daemon older than the threshold = kill + restart.
# Threshold defaults to 120s, not 60s: a healthy round can legitimately
# go ~95s between heartbeat touches (35s long-poll + 60s token-expired
# sleep), so 60s would false-kill a healthy daemon.
set -uo pipefail
STATE="$HOME/wechat-state"
mkdir -p "$STATE"
exec 9>"$STATE/ilink-daemon-supervisor.lock"
flock -n 9 || exit 0
export TZ=Asia/Shanghai
export ILINK_DATA_DIR="$HOME/wechat-data"
export ILINK_HOOK_STATE_DIR="$STATE"
HB="$STATE/ilink-daemon-heartbeat"
LOG="$STATE/ilink-daemon-stdout.log"
STALE="${ILINK_DAEMON_HB_STALE_SECS:-120}"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] supervisor: $*" >>"$LOG"; }

daemon_pid() { pgrep -f "ilink.py daemon --state-dir $STATE" 2>/dev/null | head -n 1; }

trim_log() {
  [ -f "$LOG" ] || return 0
  local n
  n=$(wc -l <"$LOG" 2>/dev/null || echo 0)
  if [ "${n:-0}" -gt 500 ] 2>/dev/null; then
    tail -n 500 "$LOG" >"$LOG.trim.$$" && mv "$LOG.trim.$$" "$LOG"
  fi
}

while true; do
  pid=$(daemon_pid)
  if [ -z "${pid:-}" ]; then
    trim_log
    # 9>&- : the daemon must not inherit the supervisor flock fd, or it
    # keeps holding the lock after the supervisor dies and every
    # relaunched supervisor exits immediately on flock -n (2026-12-30).
    "$HOME/wechat-bridge/.venv/bin/python" "$HOME/wechat-bridge/ilink.py" \
      daemon --state-dir "$STATE" >>"$LOG" 2>&1 9>&- &
    log "daemon started pid=$!"
    sleep 5
    continue
  fi
  # Reap our own exited child: a zombie still matches pgrep and would
  # otherwise look like a wedged daemon forever.
  pstat=$(ps -o stat= -p "$pid" 2>/dev/null | tr -d ' ')
  case "$pstat" in
    Z*) wait "$pid" 2>/dev/null; sleep 1; continue ;;
  esac
  now=$(date +%s)
  hb_mtime=$(stat -c %Y "$HB" 2>/dev/null || echo 0)
  daemon_age=$(ps -o etimes= -p "$pid" 2>/dev/null | tr -d ' ')
  case "$daemon_age" in ''|*[!0-9]*) daemon_age=0 ;; esac
  hb_age=$((now - hb_mtime))
  if [ "$daemon_age" -gt "$STALE" ] && { [ "$hb_mtime" -eq 0 ] || [ "$hb_age" -gt "$STALE" ]; }; then
    log "daemon pid=$pid wedged (heartbeat age ${hb_age}s, daemon age ${daemon_age}s), restarting"
    kill -TERM "$pid" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      kill -0 "$pid" 2>/dev/null || break
      # A zombie child is already dead; wait() below reaps it.
      case "$(ps -o stat= -p "$pid" 2>/dev/null | tr -d ' ')" in Z*) break ;; esac
      sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then
      case "$(ps -o stat= -p "$pid" 2>/dev/null | tr -d ' ')" in
        Z*) ;;
        *) kill -KILL "$pid" 2>/dev/null || true ;;
      esac
    fi
    wait "$pid" 2>/dev/null || true
  fi
  sleep 5
done
