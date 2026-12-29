#!/usr/bin/env python3
"""Reminder state: add/list/ack/snooze/cancel; due snoozes re-push via wrapper."""
import json,sys,os,datetime,subprocess
F=os.path.expanduser('~/hooks/state/wechat-reminders.jsonl')
def load():
    try: return [json.loads(l) for l in open(F) if l.strip()]
    except FileNotFoundError: return []
def save(rows):
    t=F+'.tmp'; open(t,'w').write(''.join(json.dumps(r,ensure_ascii=False)+'\n' for r in rows)); os.replace(t,F)
now=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8)))
cmd=sys.argv[1] if len(sys.argv)>1 else 'list'
rows=load()
if cmd=='add':
    rid=f"r{int(now.timestamp())}"; rows.append({'id':rid,'text':sys.argv[2],'state':'pending','ts':now.isoformat(),'due':None}); save(rows); print(rid)
elif cmd=='list':
    for r in rows: print(r['id'],r['state'],r.get('due') or '',r['text'])
elif cmd in ('ack','cancel','snooze'):
    rid=sys.argv[2] if len(sys.argv)>2 else (rows[-1]['id'] if rows else '')
    for r in rows:
        if r['id']==rid:
            if cmd=='ack': r['state']='done'
            if cmd=='cancel': r['state']='cancelled'
            if cmd=='snooze':
                mins=int(sys.argv[3]) if len(sys.argv)>3 else 10
                r['state']='snoozed'; r['due']=(now+datetime.timedelta(minutes=mins)).isoformat()
            print(r['id'],r['state'],r.get('due') or '')
    save(rows)
elif cmd=='due':  # called by maintenance: re-push due snoozes
    for r in rows:
        if r['state']=='snoozed' and r.get('due') and datetime.datetime.fromisoformat(r['due'])<=now:
            p=subprocess.run(['bash',os.path.expanduser('~/workspace/scripts/send_wechat_brief.sh'),f"snooze-{r['id']}-{int(now.timestamp())}"],
                             input=f"提醒（延期到现在）：{r['text']}\n回复 完成 / 延后10分钟 / 取消",capture_output=True,text=True)
            if 'PROACTIVE_OK' in p.stdout: r['state']='pending'; r['due']=None; print('repushed',r['id'])
    save(rows)
