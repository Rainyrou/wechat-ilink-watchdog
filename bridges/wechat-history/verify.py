"""Exercise the real bridge without printing messages, names, IDs, or tokens."""
import argparse
import datetime
import json
import os
from pathlib import Path
import sqlite3
import urllib.error
import urllib.parse
import urllib.request

parser = argparse.ArgumentParser()
parser.add_argument('--base', default='http://127.0.0.1:18766')
parser.add_argument('--keyword', default='\u4eca\u5929', help='A known matching keyword; omitted from reports.')
args = parser.parse_args()
state = Path(os.environ.get('WECHAT_MUSE_STATE_DIR', Path(os.environ['LOCALAPPDATA']) / 'WeChatMuseBridge')).resolve()
token = (state / 'token.secret').read_text(encoding='utf-8').strip()
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

def request(base, route, params=None, auth=True):
    url = base + route + ('?' + urllib.parse.urlencode(params) if params else '')
    headers = {'Authorization': 'Bearer ' + token} if auth else {}
    try:
        with opener.open(urllib.request.Request(url, headers=headers), timeout=120) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        return error.code, None

base = args.base.rstrip('/')
report = {'testedAt': datetime.datetime.now(datetime.timezone.utc).isoformat(), 'base': base, 'executionScope': 'requests_from_this_machine', 'tlsCertificateVerification': 'standard_CA_and_hostname' if base.startswith('https://') else 'not_applicable', 'tests': {}}
for route in ('/bridge/status', '/bridge/docs', '/api/conversations', '/api/messages', '/api/search', '/api/backups/file/example.zip', '/unknown'):
    code, _ = request(base, route, auth=False)
    assert code == 401
report['tests']['unauthenticatedRoutes'] = {'status': 401, 'routesTested': 7}
with opener.open(urllib.request.Request(base + '/bridge/docs', headers={'Authorization': 'Bearer ' + token}), timeout=120) as docs_response:
    docs = docs_response.read().decode('utf-8')
    assert docs_response.status == 200 and 'missing_conversation' in docs and 'conversation' in docs
report['tests']['authenticatedDocumentation'] = {'status': 200}
for alias in ('conversationId', 'id', 'chatId'):
    code, _ = request(base, '/api/messages', {alias: 'example@chatroom'})
    assert code == 400
report['tests']['incorrectMessageParameterHint'] = {'status': 400, 'aliasesTested': 3}
code, status = request(base, '/bridge/status')
assert code == 200 and status['ready']
code, conversations = request(base, '/api/conversations', {'limit': 1000})
assert code == 200 and conversations['total'] > 0
groups = [item for item in conversations['items'] if item['isGroup']]
target = next(item for item in groups if item['count'] >= 20)
report['tests']['conversations'] = {'status': code, 'total': conversations['total'], 'groups': len(groups)}
code, messages = request(base, '/api/messages', {'conversation': target['id'], 'limit': 20})
assert code == 200 and len(messages['items']) == 20
assert [item['time'] for item in messages['items']] == sorted(item['time'] for item in messages['items'])
report['tests']['groupRecentMessages'] = {'status': code, 'returned': len(messages['items'])}
code, search = request(base, '/api/search', {'q': args.keyword, 'limit': 5})
assert code == 200 and search['total'] > 0 and search['items']
report['tests']['keywordSearch'] = {'status': code, 'matches': search['total'], 'returned': len(search['items'])}
day = datetime.datetime.fromtimestamp(messages['items'][-1]['time'], datetime.timezone(datetime.timedelta(hours=8))).date().isoformat()
code, dated = request(base, '/api/messages', {'conversation': target['id'], 'from': day, 'to': day, 'limit': 20})
assert code == 200 and dated['items']
assert all(datetime.datetime.fromtimestamp(item['time'], datetime.timezone(datetime.timedelta(hours=8))).date().isoformat() == day for item in dated['items'])
report['tests']['dateRange'] = {'status': code, 'returned': len(dated['items'])}
for ip in status['tailscaleAddresses']:
    remote_base = 'http://' + ip + ':18766'
    unauthorized, _ = request(remote_base, '/bridge/status', auth=False)
    authorized, result = request(remote_base, '/api/conversations', {'limit': 2})
    assert unauthorized == 401 and authorized == 200 and len(result['items']) == 2
    report['tests']['tailscaleAddressFromThisPC'] = {'address': remote_base, 'withoutToken': unauthorized, 'withToken': authorized}
con = sqlite3.connect((state / 'archive.db').resolve().as_uri() + '?mode=ro&immutable=1', uri=True)
report['archive'] = {'messages': con.execute('SELECT count(*) FROM messages').fetchone()[0], 'conversations': con.execute('SELECT count(*) FROM conversations').fetchone()[0], 'groups': con.execute('SELECT count(*) FROM conversations WHERE is_group=1').fetchone()[0], 'selfMessages': con.execute('SELECT count(*) FROM messages WHERE self=1').fetchone()[0]}
con.close()
report['notYetTested'] = ['queries_from_another_device', 'public_ip_from_external_network', 'manual_wechat_send_receive']
filename = 'verification-https.json' if base.startswith('https://') else 'verification.json'
(state / filename).write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps(report, ensure_ascii=False, indent=2))
