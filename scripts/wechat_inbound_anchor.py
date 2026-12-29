#!/usr/bin/env python3
"""Quota anchor: record the real inbound time of a WeChat batch.

Usage: wechat_inbound_anchor.py <processing_file> <first_message_id>

The anchor timestamp is the batch file's mtime (set when the batch
landed in pending; mv to processing preserves it), floored to whole
seconds to match the integer-second send audit log. The anchor only
moves forward for a strictly newer message_id, so re-claiming the
same (or an older) batch after a crash never resets the quota window.
"""
import json, os, sys

ANCHOR = os.environ.get('WECHAT_ANCHOR_FILE',
                        os.path.expanduser('~/hooks/state/wechat-last-inbound'))
META = ANCHOR + '.json'


def main():
    batch_file, msg_id = sys.argv[1], int(sys.argv[2])
    ts = int(os.path.getmtime(batch_file))
    try:
        cur = json.load(open(META))
    except Exception:
        cur = {'message_id': 0, 'ts': 0}
    if msg_id <= cur.get('message_id', 0):
        print('ANCHOR_KEPT', cur.get('message_id'), cur.get('ts'))
        return
    os.makedirs(os.path.dirname(ANCHOR), exist_ok=True)
    with open(META, 'w') as fh:
        json.dump({'message_id': msg_id, 'ts': ts}, fh)
    with open(ANCHOR, 'w'):
        pass
    os.utime(ANCHOR, (ts, ts))
    print('ANCHOR_SET', msg_id, ts)


if __name__ == '__main__':
    main()
