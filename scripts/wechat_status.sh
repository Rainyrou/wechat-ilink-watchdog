#!/usr/bin/env bash
# WeChat bridge status: health, token age, quota used, queue depth.
python3 - <<'PY'
import json,os,datetime,subprocess
now=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))
def age(p):
    try: return (now.timestamp()-os.path.getmtime(p))/3600
    except Exception: return None
ta=age('/home/hatch/hooks/state/wechat-last-inbound')
since=os.path.getmtime('/home/hatch/hooks/state/wechat-last-inbound') if ta is not None else 0
used=0
try:
    used=sum(1 for l in open('/home/hatch/wechat-data/send_audit.jsonl')
             if (r:=json.loads(l)).get('result')=='ok' and r.get('ts',0)>=since)
except Exception: pass
q=0
try: q=sum(1 for l in open('/home/hatch/hooks/state/wechat-push-queue.jsonl') if l.strip())
except Exception: pass
env=dict(os.environ,ILINK_DATA_DIR='/home/hatch/wechat-data')
h=subprocess.run(['/home/hatch/wechat-bridge/.venv/bin/python','/home/hatch/wechat-bridge/ilink.py','health'],
                 capture_output=True,text=True,env=env).stdout.strip().splitlines()
print(f"health: {h[-1] if h else 'unknown'}")
print(f"token age: {ta:.1f}h since your last WeChat message" if ta is not None else "token age: unknown")
print(f"outbound this cycle: {used} (community quota ~10, guard queues non-alerts at 9)")
print(f"queued pushes: {q}")
if ta is not None and ta>24: print("state: push window likely expired -> send any WeChat message to refresh")
elif used>=9: print("state: quota near limit -> non-alert pushes queue, alerts still send")
elif q>0: print("state: queued pushes waiting -> they flush after your next reply")
else: print("state: healthy, nothing waiting")
try:
    import json as _j
    _r=[_j.loads(l) for l in open('/home/hatch/hooks/state/wechat-reminders.jsonl') if l.strip()]
    _p=[r for r in _r if r['state'] in ('pending','snoozed')]
    print(f"reminders waiting: {len(_p)}"+(''.join(f"\n- {r['id']} {r['state']} {r['text']}" for r in _p)))
except Exception: print("reminders waiting: 0")
PY
