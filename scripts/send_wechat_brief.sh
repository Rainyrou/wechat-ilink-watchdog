#!/usr/bin/env bash
# Send text (stdin) to owner's WeChat via iLink proactive push.
# On failure (e.g. context_token expired), queue it; flushed on next inbound.
# Usage: send_wechat_brief.sh <idempotency-key> < body.txt
#        send_wechat_brief.sh --flush   (deliver queued pushes, fresh token)
set -uo pipefail
QUEUE=$HOME/hooks/state/wechat-push-queue.jsonl
if [ -z "${WECHAT_QUEUE_LOCKED:-}" ]; then exec 9>"$HOME/hooks/state/wechat-push-queue.lock"; flock 9; export WECHAT_QUEUE_LOCKED=1; fi
mkdir -p "$(dirname "$QUEUE")"
OWNER=$(python3 -c "import json;print(json.load(open('/home/hatch/wechat-data/owner.json'))['owner_ids'][0])")
send_one() { # key, text-file
  ILINK_DATA_DIR=$HOME/wechat-data $HOME/wechat-bridge/.venv/bin/python \
    $HOME/wechat-bridge/ilink.py proactive "$OWNER" - --key "$1" < "$2"
}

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
  python3 - "$QUEUE" <<'PY'
import json,sys,subprocess,os,tempfile
q=sys.argv[1]; rows=[json.loads(l) for l in open(q) if l.strip()]
import datetime
now=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))
def age_h(r):
    try: return (now-datetime.datetime.fromisoformat(r['ts'])).total_seconds()/3600
    except Exception: return 0
rows=[r for r in rows if age_h(r)<=24][-20:]
briefs=[r for r in rows if r['key'].startswith('brief-')]
if len(briefs)>1: rows=[r for r in rows if r not in briefs[:-1]]  # only latest brief matters
left=[]
for r in rows:
    with tempfile.NamedTemporaryFile('w',delete=False) as f:
        f.write(r['text']); tf=f.name
    p=subprocess.run(['bash',os.path.expanduser('~/workspace/scripts/send_wechat_brief.sh'),r['key']],
                     stdin=open(tf),capture_output=True,text=True)
    os.unlink(tf)
    if 'PROACTIVE_OK' in p.stdout or 'SEND_ALREADY_SENT' in p.stdout:
        print('FLUSHED',r['key'])
    else:
        left.append(r); print('STILL_QUEUED',r['key'])
import os as _o; _t=q+'.tmp'; open(_t,'w').write(''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in left)); _o.replace(_t,q)
PY
  exit 0
fi
KEY=${1:?key required}
TMP=$(mktemp); cat > "$TMP"

# Quota guard (community-reported: ~10 outbound per inbound cycle, 24h window).
# Reserve the last slots for alerts: non-alert pushes queue at >=9 since last inbound.
if ! grep -q '⚠️' "$TMP"; then
  USED=$(python3 - <<'PYEOF'
import json,os
try:
    since=os.path.getmtime('/home/hatch/hooks/state/wechat-last-inbound') if os.path.exists('/home/hatch/hooks/state/wechat-last-inbound') else 0
    n=sum(1 for l in open('/home/hatch/wechat-data/send_audit.jsonl')
          if (r:=json.loads(l)).get('result')=='ok' and r.get('ts',0)>=since)
    print(n)
except Exception: print(0)
PYEOF
)
  if [ "${USED:-0}" -ge 9 ]; then
    python3 - "$QUEUE" "$KEY" "$TMP" <<'PYEOF'
import json,sys,datetime
q,key,tf=sys.argv[1:4]
rows=[]
try: rows=[json.loads(l) for l in open(q) if l.strip()]
except FileNotFoundError: pass
if not any(r['key']==key for r in rows):
    rows=[r for r in rows if (datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))-datetime.datetime.fromisoformat(r['ts'])).total_seconds()<=86400][-19:]
    rows=[r for r in rows if (datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))-datetime.datetime.fromisoformat(r['ts'])).total_seconds()<=86400][-19:]
    rows.append({'ts':datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(),'key':key,'text':open(tf).read()})
    import os as _o; _t=q+'.tmp'; open(_t,'w').write(''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in rows)); _o.replace(_t,q)
print('QUEUED_QUOTA',key)
PYEOF
    rm -f "$TMP"; exit 0
  fi
fi
OUT=$(send_one "$KEY" "$TMP" 2>&1); RC=$?
echo "$OUT"
if ! echo "$OUT" | grep -qE 'PROACTIVE_OK|SEND_ALREADY_SENT'; then
  python3 - "$QUEUE" "$KEY" "$TMP" <<'PY'
import json,sys,datetime
q,key,tf=sys.argv[1:4]
rows=[]
try: rows=[json.loads(l) for l in open(q) if l.strip()]
except FileNotFoundError: pass
if not any(r['key']==key for r in rows):
    rows=[r for r in rows if (datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))-datetime.datetime.fromisoformat(r['ts'])).total_seconds()<=86400][-19:]
    rows.append({'ts':datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(),
                 'key':key,'text':open(tf).read()})
    import os as _o; _t=q+'.tmp'; open(_t,'w').write(''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in rows)); _o.replace(_t,q)
print('QUEUED',key)
PY
fi
rm -f "$TMP"
exit $RC
