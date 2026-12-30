#!/usr/bin/env bash
set -uo pipefail
source "$HATCH_HOOK_RUNTIME"
export TZ=Asia/Shanghai
STATE=$HOME/hooks/state
mkdir -p "$STATE"
NOW=$(date +%s)
# watchdog every 15 min (script only; wake only when unhealthy)
LAST=$(cat "$STATE/ilink-watchdog-last" 2>/dev/null || echo 0)
if [ $((NOW-LAST)) -ge 900 ]; then
  echo "$NOW" > "$STATE/ilink-watchdog-last"
  OUT=$(ILINK_DATA_DIR=$HOME/wechat-data ILINK_HOOK_STATE_DIR=$HOME/wechat-state $HOME/wechat-bridge/.venv/bin/python $HOME/wechat-bridge/ilink.py watchdog 2>&1) || true
  case "$OUT" in
    WATCHDOG_OK*|"") ;;
    *) wake "bridge_unhealthy" "{\"detail\":\"watchdog reported a problem\"}"; exit 0 ;;
  esac
fi
# daemon heartbeat stale > 180s: alert (keep-alive should heal in ~5s;
# stale this long means keep-alive itself is broken)
HB=$HOME/wechat-state/ilink-daemon-heartbeat
if [ -f "$HB" ]; then
  HB_AGE=$((NOW - $(stat -c %Y "$HB")))
  if [ "$HB_AGE" -gt 180 ]; then
    wake "bridge_unhealthy" "{\"detail\":\"daemon heartbeat stale ${HB_AGE}s\"}"
    exit 0
  fi
fi
# pending unclaimed > 120s
if [ -f "$HOME/wechat-state/ilink-pending.json" ]; then
  AGE=$((NOW - $(stat -c %Y "$HOME/wechat-state/ilink-pending.json")))
  if [ "$AGE" -gt 120 ]; then
    wake "pending_unclaimed" "{\"age_secs\":$AGE}"
    exit 0
  fi
fi
# snapshot: refresh only when stale (>4h) AND memory changed since snapshot
SNAP=$STATE/shared-context.md
if [ ! -f "$SNAP" ]; then
  wake "context_snapshot_due" '{}'; exit 0
fi
SNAP_AGE=$((NOW - $(stat -c %Y "$SNAP")))
if [ "$SNAP_AGE" -ge 14400 ] && [ "$HOME/MEMORY.md" -nt "$SNAP" ]; then
  wake "context_snapshot_due" '{}'
  exit 0
fi
# memory merge daily after 07:54, only if new events exist
TODAY=$(date +%F)
MERGED=$(cat "$STATE/ilink-merge-last-date" 2>/dev/null || echo "")
if [ "$MERGED" != "$TODAY" ] && [ "$(date +%H%M)" -ge 0754 ] && grep -q '"status": *"new"\|"status":"new"' "$STATE/memory-events.jsonl" 2>/dev/null; then
  wake "memory_merge_due" '{}'
  exit 0
fi
silent "maintenance ok" '{}'