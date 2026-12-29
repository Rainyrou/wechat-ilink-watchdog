"""Reuse the existing archive builder, retaining the actual account identity."""
import importlib.util
from contextlib import closing
import json
import os
from pathlib import Path
import sqlite3

project = Path(os.environ.get('WECHAT_VIEWER_PROJECT', Path.home() / 'Desktop/git-clone/wechat-viewer')).resolve()
state = Path(os.environ.get('WECHAT_MUSE_STATE_DIR', Path(os.environ['LOCALAPPDATA']) / 'WeChatMuseBridge')).resolve()
source_archive = project / 'private/archive.db'
with closing(sqlite3.connect(source_archive.resolve().as_uri() + '?mode=ro&immutable=1', uri=True)) as previous:
    account = json.loads(previous.execute("SELECT value FROM metadata WHERE key='account'").fetchone()[0])
spec = importlib.util.spec_from_file_location('existing_archive_builder', project / 'build-archive.py')
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)
builder.build(state / 'decrypted', state / 'archive.db', account)
