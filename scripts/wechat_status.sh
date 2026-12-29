#!/usr/bin/env bash
# WeChat bridge status: health, token age, quota used, queue depth.
# Honest-state rules: a bad/unknown health verdict, an unreadable queue
# or reminder file must surface as such -- never as "healthy, 0 waiting".
python3 - <<'PY'
import json,os,datetime,subprocess
now=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))
ANCHOR=os.environ.get('WECHAT_ANCHOR_FILE','/home/hatch/hooks/state/wechat-last-inbound')
AUDIT=os.environ.get('WECHAT_AUDIT_FILE','/home/hatch/wechat-data/send_audit.jsonl')
QUEUE=os.environ.get('WECHAT_QUEUE_FILE','/home/hatch/hooks/state/wechat-push-queue.jsonl')
REMIND=os.environ.get('WECHAT_REMINDERS_FILE','/home/hatch/hooks/state/wechat-reminders.jsonl')
# Anchor authority is the meta json; file mtime is only a mirror.
since=None
try: since=int(json.load(open(ANCHOR+'.json'))['ts'])
except Exception:
    try: since=int(os.path.getmtime(ANCHOR))
    except Exception: since=None
ta=(now.timestamp()-since)/3600 if since is not None else None
try:
    used=sum(1 for l in open(AUDIT)
             if (r:=json.loads(l)).get('result')=='ok'
             and since is not None and r.get('ts',0)>=since)
except FileNotFoundError: used=0
except Exception: used=None
try: q=sum(1 for l in open(QUEUE) if l.strip())
except FileNotFoundError: q=0
except Exception: q=None
# Health: WECHAT_HEALTH_FILE is a test stub (file with health output).
stub=os.environ.get('WECHAT_HEALTH_FILE')
try:
    if stub:
        h=open(stub).read().strip().splitlines()
    else:
        env=dict(os.environ,ILINK_DATA_DIR='/home/hatch/wechat-data')
        h=subprocess.run(['/home/hatch/wechat-bridge/.venv/bin/python',
                          '/home/hatch/wechat-bridge/ilink.py','health'],
                         capture_output=True,text=True,env=env,
                         timeout=30).stdout.strip().splitlines()
except Exception:
    h=[]
verdict=next((l.split(':',1)[1].strip() for l in reversed(h)
              if l.startswith('verdict:')), None)
print(f"health: verdict: {verdict}" if verdict else "health: unknown")
print(f"token age: {ta:.1f}h since your last WeChat message" if ta is not None else "token age: unknown")
print(f"outbound this cycle: {used} (community quota ~10, guard queues non-alerts at 9)"
      if used is not None else "outbound this cycle: unknown")
print(f"queued pushes: {q}" if q is not None else "queued pushes: unknown")
try:
    _r=[json.loads(l) for l in open(REMIND) if l.strip()]
    _p=[r for r in _r if r['state'] in ('pending','snoozed','queued')]
    remind_line=(f"reminders waiting: {len(_p)}"
                 +''.join(f"\n- {r['id']} {r['state']} {r['text']}" for r in _p))
    remind_n=len(_p)
except FileNotFoundError:
    remind_line="reminders waiting: 0"; remind_n=0
except Exception:
    remind_line="reminders waiting: unknown"; remind_n=None
if verdict is None:
    print("state: health unknown -> cannot confirm bridge is OK, check ilink health")
elif verdict.upper()!='OK':
    print(f"state: unhealthy (verdict {verdict}) -> see health output above, may need re-scan or fix")
elif q is None or remind_n is None or used is None or ta is None:
    print("state: unknown -> some state files unreadable, counts above may be incomplete")
elif ta>24: print("state: push window likely expired -> send any WeChat message to refresh")
elif used>=9: print("state: quota near limit -> non-alert pushes queue, alerts still send")
elif q>0: print("state: queued pushes waiting -> they flush after your next reply")
elif remind_n>0: print("state: healthy, reminders waiting (listed below)")
else: print("state: healthy, nothing waiting")
print(remind_line)
PY
