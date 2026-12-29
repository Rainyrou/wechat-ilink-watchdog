#!/usr/bin/env bash
# Send text (stdin) to owner's WeChat via iLink proactive push.
# On failure (e.g. context_token expired), queue it; flushed on next inbound.
# Usage: send_wechat_brief.sh <idempotency-key> < body.txt
#        send_wechat_brief.sh --flush   (deliver queued pushes, fresh token)
# Reminder deliveries (key reminder-*): flush re-validates against the
# reminder record before sending (acked/snoozed/cancelled => dropped),
# writes back delivered on success, and evicted when a queued reminder
# is trimmed/expired out of the queue so it gets re-pushed, not stranded.
set -uo pipefail
QUEUE=${WECHAT_QUEUE_FILE:-$HOME/hooks/state/wechat-push-queue.jsonl}
REMINDERS=${WECHAT_REMINDERS_SCRIPT:-$HOME/workspace/scripts/wechat_reminders.py}
SELF=${WECHAT_BRIEF_SCRIPT:-$HOME/workspace/scripts/send_wechat_brief.sh}
mkdir -p "$(dirname "$QUEUE")" || exit 1
if [ -z "${WECHAT_QUEUE_LOCKED:-}" ]; then
  exec 9>"$(dirname "$QUEUE")/wechat-push-queue.lock" || exit 1
  flock -w 30 9 || { echo QUEUE_LOCK_FAILED; exit 1; }
  export WECHAT_QUEUE_LOCKED=1
fi
OWNER=$(python3 -c "import json;print(json.load(open('/home/hatch/wechat-data/owner.json'))['owner_ids'][0])")
send_one() { # key, text-file
  if [ -n "${WECHAT_ILINK_PY:-}" ]; then  # test stub override
    python3 "$WECHAT_ILINK_PY" proactive "$OWNER" - --key "$1" < "$2"
  else
    ILINK_DATA_DIR=$HOME/wechat-data $HOME/wechat-bridge/.venv/bin/python \
      $HOME/wechat-bridge/ilink.py proactive "$OWNER" - --key "$1" < "$2"
  fi
}
# Shared python helpers for queue trims: notify reminders evicted.
read -r -d '' EVICT_PY <<'PYEOF' || true
import subprocess,os
def notify_evicted(keys):
    for k in keys:
        if k.startswith('reminder-'):
            subprocess.run(['python3',os.environ.get(
                'WECHAT_REMINDERS_SCRIPT',
                os.path.expanduser('~/workspace/scripts/wechat_reminders.py')),
                'evicted',k],capture_output=True,text=True)
PYEOF
export WECHAT_REMINDERS_SCRIPT="$REMINDERS"

if [ "${1:-}" = "--list" ]; then [ -s "$QUEUE" ] && cat "$QUEUE" || echo QUEUE_EMPTY; exit 0; fi
if [ "${1:-}" = "--cancel" ]; then
  python3 - "$QUEUE" "${2:?key required}" <<'PYEOF'
import json,sys,os
q,key=sys.argv[1:3]
rows=[json.loads(l) for l in open(q) if l.strip()] if os.path.exists(q) else []
left=[r for r in rows if r['key']!=key]
t=q+'.tmp'; open(t,'w').write(''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in left)); os.replace(t,q)
print('CANCELLED',key,'removed',len(rows)-len(left))
PYEOF
  exit 0
fi
if [ "${1:-}" = "--flush" ]; then
  [ -s "$QUEUE" ] || { echo QUEUE_EMPTY; exit 0; }
  EVICT_PY="$EVICT_PY" SELF="$SELF" python3 - "$QUEUE" <<'PY'
import json,sys,subprocess,os,tempfile,datetime
exec(os.environ['EVICT_PY'])
q=sys.argv[1]; all_rows=[json.loads(l) for l in open(q) if l.strip()]
now=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))
def age_h(r):
    try: return (now-datetime.datetime.fromisoformat(r['ts'])).total_seconds()/3600
    except Exception: return 0
rows=[r for r in all_rows if age_h(r)<=24][-20:]
briefs=[r for r in rows if r['key'].startswith('brief-')]
if len(briefs)>1: rows=[r for r in rows if r not in briefs[:-1]]  # only latest brief matters
kept={id(r) for r in rows}
notify_evicted([r['key'] for r in all_rows if id(r) not in kept])
left=[]
for r in rows:
    if r['key'].startswith('reminder-'):
        # Reminder record decides whether this delivery is still valid.
        v=subprocess.run(['python3',os.environ['WECHAT_REMINDERS_SCRIPT'],
                          'valid',r['key']],capture_output=True,text=True)
        if v.returncode!=0:
            print('DROPPED_INVALID',r['key']); continue
    with tempfile.NamedTemporaryFile('w',delete=False) as f:
        f.write(r['text']); tf=f.name
    p=subprocess.run(['bash',os.environ['SELF'],r['key']],
                     stdin=open(tf),capture_output=True,text=True)
    os.unlink(tf)
    if 'PROACTIVE_OK' in p.stdout or 'SEND_ALREADY_SENT' in p.stdout:
        print('FLUSHED',r['key'])
        if r['key'].startswith('reminder-'):
            subprocess.run(['python3',os.environ['WECHAT_REMINDERS_SCRIPT'],
                            'delivered',r['key']],capture_output=True,text=True)
    else:
        left.append(r); print('STILL_QUEUED',r['key'])
t=q+'.tmp'; open(t,'w').write(''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in left)); os.replace(t,q)
PY
  exit 0
fi
KEY=${1:?key required}
TMP=$(mktemp); cat > "$TMP"

# Quota guard (community-reported: ~10 outbound per inbound cycle, 24h window).
# Reserve the last slots for alerts: non-alert pushes queue at >=9 since last inbound.
# Anchor authority is the meta json ts; the anchor file mtime is a mirror only.
if ! grep -q '⚠️' "$TMP"; then
  USED=$(python3 - <<'PYEOF'
import json,os
try:
    _a=os.environ.get('WECHAT_ANCHOR_FILE','/home/hatch/hooks/state/wechat-last-inbound')
    try: since=int(json.load(open(_a+'.json'))['ts'])
    except Exception: since=int(os.path.getmtime(_a)) if os.path.exists(_a) else 0
    n=sum(1 for l in open(os.environ.get('WECHAT_AUDIT_FILE','/home/hatch/wechat-data/send_audit.jsonl'))
          if (r:=json.loads(l)).get('result')=='ok' and r.get('ts',0)>=since)
    print(n)
except Exception: print(0)
PYEOF
)
  if [ "${USED:-0}" -ge 9 ]; then
    EVICT_PY="$EVICT_PY" python3 - "$QUEUE" "$KEY" "$TMP" <<'PYEOF'
import json,sys,datetime,os
exec(os.environ['EVICT_PY'])
q,key,tf=sys.argv[1:4]
rows=[]
try: rows=[json.loads(l) for l in open(q) if l.strip()]
except FileNotFoundError: pass
if not any(r['key']==key for r in rows):
    now=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))
    kept=[r for r in rows if (now-datetime.datetime.fromisoformat(r['ts'])).total_seconds()<=86400][-19:]
    notify_evicted([r['key'] for r in rows if r not in kept])
    kept.append({'ts':now.isoformat(),'key':key,'text':open(tf).read()})
    t=q+'.tmp'; open(t,'w').write(''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in kept)); os.replace(t,q)
print('QUEUED_QUOTA',key)
PYEOF
    rm -f "$TMP"; exit 0
  fi
fi
OUT=$(send_one "$KEY" "$TMP" 2>&1); RC=$?
echo "$OUT"
if ! echo "$OUT" | grep -qE 'PROACTIVE_OK|SEND_ALREADY_SENT'; then
  EVICT_PY="$EVICT_PY" python3 - "$QUEUE" "$KEY" "$TMP" <<'PY'
import json,sys,datetime,os
exec(os.environ['EVICT_PY'])
q,key,tf=sys.argv[1:4]
rows=[]
try: rows=[json.loads(l) for l in open(q) if l.strip()]
except FileNotFoundError: pass
if not any(r['key']==key for r in rows):
    now=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))
    kept=[r for r in rows if (now-datetime.datetime.fromisoformat(r['ts'])).total_seconds()<=86400][-19:]
    notify_evicted([r['key'] for r in rows if r not in kept])
    kept.append({'ts':now.isoformat(),'key':key,'text':open(tf).read()})
    t=q+'.tmp'; open(t,'w').write(''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in kept)); os.replace(t,q)
print('QUEUED',key)
PY
fi
rm -f "$TMP"
exit $RC
