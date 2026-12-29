'use strict';
const test = require('node:test'), assert = require('node:assert/strict'), http = require('node:http');
const {createGateway} = require('./bridge.cjs');
const listen = server => new Promise(resolve => server.listen(0, '127.0.0.1', () => resolve(server.address().port)));
test('authentication covers every route and forwarding preserves methods without leaking the token', async t => {
  const token = 'a'.repeat(64); let upstreamCalls = 0;
  const backend = http.createServer((req, res) => {
    upstreamCalls++;
    const chunks = []; req.on('data', chunk => chunks.push(chunk)); req.on('end', () => {
      res.setHeader('Content-Type', 'application/json');
      res.end(JSON.stringify({method: req.method, path: req.url, host: req.headers.host, origin: req.headers.origin, authorization: req.headers.authorization || null, body: Buffer.concat(chunks).toString()}));
    });
  });
  const upstreamPort = await listen(backend);
  const readerInstructions = 'Use conversation=the exact items[].id; URL-encode the value.';
  const gateway = createGateway({token, upstreamPort, readerInstructions}); const port = await listen(gateway);
  t.after(() => {gateway.closeAllConnections(); gateway.close(); backend.closeAllConnections(); backend.close();});
  async function request(route, options = {}) {
    const result = await fetch('http://127.0.0.1:' + port + route, options);
    return {status: result.status, body: await result.json()};
  }
  for (const route of ['/api/conversations', '/api/backups/file/test.zip', '/bridge/status', '/bridge/docs', '/unknown']) {
    assert.equal((await request(route)).status, 401);
  }
  assert.equal((await request('/api/messages', {headers: {Authorization: 'Bearer ' + 'b'.repeat(64)}})).status, 401);
  assert.equal(upstreamCalls, 0);
  for (const alias of ['conversationId', 'id', 'chatId']) {
    const missing = await request('/api/messages?' + alias + '=test', {headers: {Authorization: 'Bearer ' + token}});
    assert.equal(missing.status, 400); assert.equal(missing.body.error, 'missing_conversation');
    assert.equal(missing.body.documentation, '/bridge/docs');
  }
  assert.equal(upstreamCalls, 0);
  const docResponse = await fetch('http://127.0.0.1:' + port + '/bridge/docs', {headers: {Authorization: 'Bearer ' + token}});
  assert.equal(docResponse.status, 200); assert.equal(await docResponse.text(), readerInstructions);
  assert.equal(upstreamCalls, 0);
  const validMessages = await request('/api/messages?conversation=example%40chatroom&limit=20', {headers: {Authorization: 'Bearer ' + token}});
  assert.equal(validMessages.status, 200); assert.equal(validMessages.body.path, '/api/messages?conversation=example%40chatroom&limit=20');
  const result = await request('/api/search?q=test&limit=20', {headers: {Authorization: 'Bearer ' + token, Origin: 'http://100.64.0.1:18766'}});
  assert.equal(result.status, 200); assert.equal(result.body.path, '/api/search?q=test&limit=20');
  assert.equal(result.body.host, '127.0.0.1:' + upstreamPort); assert.equal(result.body.origin, 'http://127.0.0.1:' + upstreamPort);
  assert.equal(result.body.authorization, null);
  const posted = await request('/api/backups/restore', {method: 'POST', headers: {Authorization: 'Bearer ' + token, 'Content-Type': 'application/json'}, body: '{"test":true}'});
  assert.equal(posted.body.method, 'POST'); assert.equal(posted.body.body, '{"test":true}');
  assert.equal((await request('/bridge/status', {headers: {Authorization: 'Bearer ' + token}})).status, 200);
});
