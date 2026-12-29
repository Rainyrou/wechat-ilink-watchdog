'use strict';
const fs = require('node:fs'), path = require('node:path'), os = require('node:os'), {spawn} = require('node:child_process');
const project = path.resolve(process.env.WECHAT_VIEWER_PROJECT || path.join(os.homedir(), 'Desktop', 'git-clone', 'wechat-viewer'));
const state = path.resolve(process.env.WECHAT_MUSE_STATE_DIR || path.join(process.env.LOCALAPPDATA, 'WeChatMuseBridge'));
try {
  const config = JSON.parse(fs.readFileSync(path.join(project, 'private', 'keys.local.json'), 'utf8').replace(/^\uFEFF/, ''));
  const results = require(path.join(project, 'decrypt.cjs')).decryptChangedSet(config, state);
  console.log(JSON.stringify({stage: 'database_copies_ready', databases: results.databases, changedDatabases: results.changedDatabases}));
  const builder = spawn('python', ['-I', '-B', path.join(__dirname, 'build-local.py')], {windowsHide: true, stdio: ['ignore', 'pipe', 'pipe']});
  builder.stdout.pipe(process.stdout);
  builder.stderr.resume();
  builder.on('error', error => {console.error(JSON.stringify({event: 'archive_builder_failed', code: error.code || error.name})); process.exitCode = 1;});
  builder.on('close', code => {if (code) {console.error(JSON.stringify({event: 'archive_builder_failed', exitCode: code})); process.exitCode = 1;}});
} catch (error) {
  console.error(JSON.stringify({event: 'existing_database_reader_failed', code: error.code || error.name}));
  process.exitCode = 1;
}
