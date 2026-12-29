#!/usr/bin/env python3
"""Reminder state: add/list/ack/snooze/cancel/due.

- add "text" [due_iso]  : due_iso like 2026-12-30T09:00:00+08:00 (optional;
                          without it the reminder is just recorded)
- due                   : push every pending/snoozed reminder whose due
                          time has passed (called by ilink-maintenance.sh
                          every poll). Delivery uses a stable key per
                          due-instance, so re-runs never duplicate.
States: pending (recorded / delivered, awaiting ack), snoozed (waiting
for due), queued (push sitting in the brief queue), done, cancelled.
"""
import fcntl, json, os, re, secrets, subprocess, sys, datetime

TZ = datetime.timezone(datetime.timedelta(hours=8))
F = os.environ.get('WECHAT_REMINDERS_FILE',
                   os.path.expanduser('~/hooks/state/wechat-reminders.jsonl'))
BRIEF = os.environ.get('WECHAT_BRIEF_SCRIPT',
                       os.path.expanduser('~/workspace/scripts/send_wechat_brief.sh'))


def now():
    return datetime.datetime.now(TZ)


def load():
    try:
        return [json.loads(l) for l in open(F) if l.strip()]
    except FileNotFoundError:
        return []


def save(rows):
    os.makedirs(os.path.dirname(F), exist_ok=True)
    t = f'{F}.tmp{os.getpid()}'
    with open(t, 'w') as fh:
        fh.write(''.join(json.dumps(r, ensure_ascii=False) + '\n' for r in rows))
    os.replace(t, F)


class locked:
    """Exclusive flock around load-modify-save so concurrent ack/add/due
    updates cannot overwrite each other."""
    def __enter__(self):
        os.makedirs(os.path.dirname(F), exist_ok=True)
        self.fh = open(F + '.lock', 'w')
        fcntl.flock(self.fh, fcntl.LOCK_EX)
        return self

    def __exit__(self, *exc):
        fcntl.flock(self.fh, fcntl.LOCK_UN)
        self.fh.close()


def parse_due(s):
    d = datetime.datetime.fromisoformat(s)
    return d if d.tzinfo else d.replace(tzinfo=TZ)


def delivery_key(r):
    # Stable per (reminder, due-instance): retries/flush dedupe on this.
    epoch = int(parse_due(r['due']).timestamp()) if r.get('due') else 0
    return f"reminder-{r['id']}-{epoch}"


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'list'
    n = now()

    if cmd == 'add':
        due = parse_due(sys.argv[3]).isoformat() if len(sys.argv) > 3 else None
        rid = f"r{int(n.timestamp() * 1000)}-{secrets.token_hex(3)}"
        with locked():
            rows = load()
            rows.append({'id': rid, 'text': sys.argv[2], 'state': 'pending',
                         'ts': n.isoformat(), 'due': due})
            save(rows)
        print(rid, due or '')
        if not due and re.search(r'明天|今晚|后天|点|分钟后|小时后|\d{1,2}:\d{2}', sys.argv[2]):
            # Text sounds time-bound but no due was passed: say so loudly
            # instead of silently recording a reminder that never pushes.
            print('WARN_DUE_MISSING', rid)
        return

    if cmd == 'list':
        for r in load():
            print(r['id'], r['state'], r.get('due') or '', r['text'])
        return

    if cmd in ('ack', 'cancel', 'snooze'):
        cancel_keys = []
        with locked():
            rows = load()
            if len(sys.argv) > 2:
                rid = sys.argv[2]
            else:  # latest actionable reminder
                act = [r for r in rows if r['state'] in ('pending', 'snoozed', 'queued')]
                rid = act[-1]['id'] if act else ''
            for r in rows:
                if r['id'] != rid:
                    continue
                if cmd == 'ack':
                    r['state'] = 'done'; r['due'] = None
                elif cmd == 'cancel':
                    if r.get('delivery_key'):
                        cancel_keys.append(r['delivery_key'])
                    r['state'] = 'cancelled'; r['due'] = None
                else:
                    mins = int(sys.argv[3]) if len(sys.argv) > 3 else 10
                    r['state'] = 'snoozed'
                    r['due'] = (n + datetime.timedelta(minutes=mins)).isoformat()
                    r.pop('delivery_key', None)
                print(r['id'], r['state'], r.get('due') or '')
            save(rows)
        for k in cancel_keys:  # drop any queued push for this reminder
            subprocess.run(['bash', BRIEF, '--cancel', k],
                           capture_output=True, text=True)
        return

    if cmd == 'due':
        with locked():
            due_rows = [dict(r) for r in load()
                        if r['state'] in ('pending', 'snoozed') and r.get('due')
                        and parse_due(r['due']) <= n]
        for snap in due_rows:
            key = delivery_key(snap)
            p = subprocess.run(
                ['bash', BRIEF, key],
                input=f"提醒：{snap['text']}\n回复 完成 / 延后10分钟 / 取消",
                capture_output=True, text=True)
            out = p.stdout or ''
            if 'PROACTIVE_OK' in out or 'SEND_ALREADY_SENT' in out:
                new_state, result = 'pending', 'delivered'
            elif 'QUEUED' in out:  # QUEUED or QUEUED_QUOTA: in queue once
                new_state, result = 'queued', 'queued'
            else:
                print('send_failed', snap['id'], out.strip()[:120])
                continue  # state untouched; next run retries same key
            with locked():
                rows = load()
                for r in rows:
                    # Apply only if nobody acked/cancelled/snoozed it
                    # while the send was in flight.
                    if (r['id'] == snap['id'] and r['state'] == snap['state']
                            and r.get('due') == snap.get('due')):
                        r['state'] = new_state
                        r['delivery_key'] = key
                        if new_state == 'pending':
                            r['due'] = None
                        print(result, r['id'], key)
                save(rows)
        return

    if cmd == 'delivered':
        # Called by send_wechat_brief.sh --flush after a queued reminder
        # push actually lands: queued -> pending (delivered, awaiting ack).
        key = sys.argv[2]
        with locked():
            rows = load()
            for r in rows:
                if r.get('delivery_key') == key and r['state'] == 'queued':
                    r['state'] = 'pending'; r['due'] = None
                    print('delivered', r['id'], key)
            save(rows)
        return

    print('usage: add "text" [due_iso] | list | ack|cancel|snooze [id] [mins] | due',
          file=sys.stderr)
    sys.exit(2)


if __name__ == '__main__':
    main()
