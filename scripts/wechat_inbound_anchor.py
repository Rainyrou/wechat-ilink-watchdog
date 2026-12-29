#!/usr/bin/env python3
"""Quota anchor: record the real inbound time of a WeChat batch.

Usage: wechat_inbound_anchor.py <processing_file> <first_message_id>

Single authority: the meta json (message_id + ts). Readers must use
meta['ts'], never the anchor file's mtime -- a stray `touch` on the
anchor file (old prompt) must not move the quota window. The anchor
file is kept only as a human-visible mirror, re-synced from meta on
every call. The anchor only moves forward for a strictly newer
message_id, so re-claiming the same (or an older) batch after a
crash never resets the quota window.
"""
import fcntl, json, os, sys

ANCHOR = os.environ.get('WECHAT_ANCHOR_FILE',
                        os.path.expanduser('~/hooks/state/wechat-last-inbound'))
META = ANCHOR + '.json'


def sync_mirror(ts):
    with open(ANCHOR, 'w'):
        pass
    os.utime(ANCHOR, (ts, ts))


def main():
    batch_file, msg_id = sys.argv[1], int(sys.argv[2])
    ts = int(os.path.getmtime(batch_file))
    os.makedirs(os.path.dirname(ANCHOR), exist_ok=True)
    with open(META + '.lock', 'w') as lock_fh:
        fcntl.flock(lock_fh, fcntl.LOCK_EX)
        try:
            cur = json.load(open(META))
        except Exception:
            cur = {'message_id': 0, 'ts': 0}
        if msg_id <= cur.get('message_id', 0):
            sync_mirror(int(cur.get('ts', 0)))  # heal any stray touch
            print('ANCHOR_KEPT', cur.get('message_id'), cur.get('ts'))
            return
        tmp = f'{META}.tmp{os.getpid()}'
        with open(tmp, 'w') as fh:
            json.dump({'message_id': msg_id, 'ts': ts}, fh)
        os.replace(tmp, META)
        sync_mirror(ts)
        print('ANCHOR_SET', msg_id, ts)


if __name__ == '__main__':
    main()
