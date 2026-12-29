#!/usr/bin/env python3
"""Reminder state: add/list/ack/snooze/cancel/due/delivered/valid/evicted.

- add "text" [due_iso]  : due_iso like 2026-12-30T09:00:00+08:00.
                          Time-bound text (明天/9点/10分钟后...) WITHOUT
                          due_iso is refused (ERROR_DUE_REQUIRED, exit 2,
                          nothing recorded) -- never confirm a timed
                          reminder that will never fire. Plain text
                          without due is recorded only, WARN_NOT_SCHEDULED.
- due                   : push every pending/snoozed reminder whose due
                          time has passed (called by ilink-maintenance.sh).
                          Stable key per due-instance, re-runs never dup.
- delivered <key>       : queued push landed -> pending (awaiting ack).
                          Also matches the race where flush lands before
                          due() saved 'queued' (same id + due epoch).
- valid <key>           : exit 0 iff that delivery is still wanted
                          (queued, or due-instance not yet superseded).
                          Flush checks this before sending, so an acked/
                          snoozed/cancelled reminder never re-pushes.
- evicted <key>         : queued push dropped by queue trim/expiry ->
                          back to snoozed due now, re-pushed next due run.
States: pending (recorded / delivered, awaiting ack), snoozed (waiting
for due), queued (push sitting in the brief queue), done, cancelled.
Lock order: reminder lock is never held while calling the brief queue;
state is saved first, queued pushes are cancelled after unlocking.
"""
import fcntl, json, os, re, secrets, subprocess, sys, datetime

TZ = datetime.timezone(datetime.timedelta(hours=8))
F = os.environ.get('WECHAT_REMINDERS_FILE',
                   os.path.expanduser('~/hooks/state/wechat-reminders.jsonl'))
BRIEF = os.environ.get('WECHAT_BRIEF_SCRIPT',
                       os.path.expanduser('~/workspace/scripts/send_wechat_brief.sh'))
TIME_BOUND = re.compile(
    r'明天|今晚|后天|今天|今早|明早|点|分钟后|小时后|天后|下周|周[一二三四五六日天]'
    r'|\d{1,2}:\d{2}|\d{1,2}月\d{1,2}[日号]')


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


def key_parts(key):
    """reminder-<id>-<epoch> -> (id, epoch) or (None, None)."""
    if not key.startswith('reminder-'):
        return None, None
    rid, _, epoch = key[len('reminder-'):].rpartition('-')
    try:
        return rid, int(epoch)
    except ValueError:
        return None, None


def matches_delivery(r, key):
    """True if row r is the live owner of delivery key: explicitly
    queued with it, or still on the same due-instance (flush won the
    race against due() saving 'queued'). Done/cancelled never match."""
    if r['state'] in ('done', 'cancelled'):
        return False
    if r.get('delivery_key') == key:
        return r['state'] in ('queued', 'pending', 'snoozed')
    rid, epoch = key_parts(key)
    return (rid == r['id'] and r['state'] in ('pending', 'snoozed')
            and r.get('due')
            and int(parse_due(r['due']).timestamp()) == epoch)


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'list'
    n = now()

    if cmd == 'add':
        text = sys.argv[2]
        if len(sys.argv) > 3:
            try:
                due = parse_due(sys.argv[3]).isoformat()
            except ValueError:
                print('ERROR_BAD_DUE', sys.argv[3])
                sys.exit(2)
        elif TIME_BOUND.search(text):
            # Refuse: recording this would let the caller confirm a
            # timed reminder that never fires.
            print('ERROR_DUE_REQUIRED', text)
            sys.exit(2)
        else:
            due = None
        rid = f"r{int(n.timestamp() * 1000)}-{secrets.token_hex(3)}"
        with locked():
            rows = load()
            rows.append({'id': rid, 'text': text, 'state': 'pending',
                         'ts': n.isoformat(), 'due': due})
            save(rows)
        print(rid, due or '')
        if not due:
            print('WARN_NOT_SCHEDULED', rid)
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
                # Any queued push for the old due-instance is void,
                # whichever way the reminder moves.
                if r.get('delivery_key'):
                    cancel_keys.append(r['delivery_key'])
                elif r.get('due'):
                    # due() may have queued this instance without
                    # having saved delivery_key yet.
                    cancel_keys.append(delivery_key(r))
                r.pop('delivery_key', None)
                if cmd == 'ack':
                    r['state'] = 'done'; r['due'] = None
                elif cmd == 'cancel':
                    r['state'] = 'cancelled'; r['due'] = None
                else:
                    mins = int(sys.argv[3]) if len(sys.argv) > 3 else 10
                    r['state'] = 'snoozed'
                    r['due'] = (n + datetime.timedelta(minutes=mins)).isoformat()
                print(r['id'], r['state'], r.get('due') or '')
            save(rows)
        # After unlocking (lock order): drop queued pushes. Even if a
        # cancel misses a flush already in flight, flush's valid-check
        # sees the saved state and drops the stale delivery.
        for k in cancel_keys:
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
                    # while the send was in flight, and delivered()
                    # has not already closed this due-instance.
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
        # push actually lands: -> pending (delivered, awaiting ack).
        key = sys.argv[2]
        with locked():
            rows = load()
            for r in rows:
                if matches_delivery(r, key):
                    r['state'] = 'pending'; r['due'] = None
                    r['delivery_key'] = key
                    print('delivered', r['id'], key)
            save(rows)
        return

    if cmd == 'valid':
        key = sys.argv[2]
        ok = any(matches_delivery(r, key) for r in load())
        print('VALID' if ok else 'INVALID', key)
        sys.exit(0 if ok else 1)

    if cmd == 'evicted':
        # Queued push was trimmed/expired out of the brief queue:
        # reschedule for immediate re-push instead of stranding 'queued'.
        key = sys.argv[2]
        with locked():
            rows = load()
            for r in rows:
                if r.get('delivery_key') == key and r['state'] == 'queued':
                    r['state'] = 'snoozed'
                    r['due'] = n.isoformat()
                    r.pop('delivery_key', None)
                    print('evicted', r['id'], key)
            save(rows)
        return

    print('usage: add "text" [due_iso] | list | ack|cancel|snooze [id] [mins]'
          ' | due | delivered|valid|evicted <key>', file=sys.stderr)
    sys.exit(2)


if __name__ == '__main__':
    main()
