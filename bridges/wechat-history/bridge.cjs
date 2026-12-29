'use strict';
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const crypto = require('node:crypto');

const HOP_HEADERS = new Set(['connection', 'keep-alive', 'proxy-authenticate', 'proxy-authorization', 'te', 'trailer', 'transfer-encoding', 'upgrade']);
function filteredHeaders(headers) {
  const omit = new Set(HOP_HEADERS);
  for (const name of String(headers.connection || '').split(',')) omit.add(name.trim().toLowerCase());
  return Object.fromEntries(Object.entries(headers).filter(([name]) => !omit.has(name.toLowerCase()) && !name.toLowerCase().startsWith('x-forwarded-')));
}
function sendJson(req, res, status, body) {
  res.writeHead(status, {'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff'});
  res.end(req.method === 'HEAD' ? undefined : JSON.stringify(body));
}
function createGateway({token, upstreamPort, getStatus = () => ({ready: true}), readerInstructions = ''}) {
  const expected = crypto.createHash('sha256').update(token).digest();
  return http.createServer((req, res) => {
    const match = /^Bearer ([A-Za-z0-9_-]{43,256})$/i.exec(req.headers.authorization || '');
    if (!match || !crypto.timingSafeEqual(expected, crypto.createHash('sha256').update(match[1]).digest())) {
      res.setHeader('WWW-Authenticate', 'Bearer realm="wechat-muse"');
      return sendJson(req, res, 401, {error: 'unauthorized'});
    }
    if (!req.url.startsWith('/') || req.url.startsWith('//')) return sendJson(req, res, 400, {error: 'invalid_request_target'});
    let url;
    try { url = new URL(req.url, 'http://localhost'); }
    catch { return sendJson(req, res, 400, {error: 'invalid_request_target'}); }
    if (url.pathname === '/bridge/status') return sendJson(req, res, 200, getStatus());
    if (url.pathname === '/bridge/docs') {
      if (!['GET', 'HEAD'].includes(req.method)) {
        res.setHeader('Allow', 'GET, HEAD');
        return sendJson(req, res, 405, {error: 'method_not_allowed'});
      }
      res.writeHead(200, {'Content-Type': 'text/markdown; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff'});
      return res.end(req.method === 'HEAD' ? undefined : readerInstructions);
    }
    if (url.pathname === '/api/messages' && !url.searchParams.get('conversation')) {
      return sendJson(req, res, 400, {error: 'missing_conversation', message: 'Use query parameter conversation with the exact items[].id returned by /api/conversations. URL-encode the value.', documentation: '/bridge/docs'});
    }
    const headers = filteredHeaders(req.headers);
    delete headers.authorization;
    headers.host = '127.0.0.1:' + upstreamPort;
    if (req.headers.origin) headers.origin = 'http://' + headers.host;
    const upstream = http.request({hostname: '127.0.0.1', port: upstreamPort, method: req.method, path: url.pathname + url.search, headers}, incoming => {
      const outgoingHeaders = filteredHeaders(incoming.headers);
      outgoingHeaders['cache-control'] = 'no-store';
      outgoingHeaders['x-content-type-options'] = 'nosniff';
      res.writeHead(incoming.statusCode, outgoingHeaders);
      incoming.on('error', () => res.destroy());
      incoming.pipe(res);
    });
    upstream.setTimeout(120000, () => upstream.destroy());
    upstream.on('error', () => {
      if (!res.headersSent) sendJson(req, res, 502, {error: 'upstream_unavailable'});
      else res.destroy();
    });
    req.on('aborted', () => upstream.destroy());
    req.on('error', () => upstream.destroy());
    res.on('close', () => { if (!res.writableFinished) upstream.destroy(); });
    req.pipe(upstream);
  });
}
function tailscaleAddresses() {
  const result = [];
  for (const [name, addresses] of Object.entries(os.networkInterfaces())) {
    if (!/tailscale/i.test(name)) continue;
    for (const item of addresses || []) {
      const octets = item.address.split('.').map(Number);
      if (item.family === 'IPv4' && octets[0] === 100 && octets[1] >= 64 && octets[1] <= 127) result.push(item.address);
    }
  }
  return [...new Set(result)];
}
async function main() {
  const project = path.resolve(process.env.WECHAT_VIEWER_PROJECT || path.join(os.homedir(), 'Desktop', 'git-clone', 'wechat-viewer'));
  const state = path.resolve(process.env.WECHAT_MUSE_STATE_DIR || path.join(process.env.LOCALAPPDATA, 'WeChatMuseBridge'));
  const archivePath = path.join(state, 'archive.db');
  if (!fs.existsSync(archivePath)) throw Object.assign(new Error(), {code: 'ARCHIVE_NOT_PREPARED'});
  const tokenPath = path.join(state, 'token.secret');
  if (!fs.existsSync(tokenPath)) fs.writeFileSync(tokenPath, crypto.randomBytes(48).toString('base64url'), {flag: 'wx', mode: 0o600});
  const token = fs.readFileSync(tokenPath, 'utf8').trim();
  if (!/^[A-Za-z0-9_-]{64}$/.test(token)) throw Object.assign(new Error(), {code: 'INVALID_LOCAL_TOKEN'});
  const readerInstructions = fs.readFileSync(path.join(__dirname, 'MUSE-READ.md'), 'utf8');
  const upstreamPort = 18765, gatewayPort = 18766;
  const backend = require(path.join(project, 'server.cjs')).createArchiveServer(archivePath, {port: upstreamPort, privateDir: state, staticRoot: project});
  await new Promise((resolve, reject) => {backend.once('error', reject); backend.listen(upstreamPort, '127.0.0.1', resolve);});
  const listeners = new Map(), pending = new Set();
  const startedAt = new Date().toISOString();
  const persistRuntime = () => fs.writeFileSync(path.join(state, 'runtime.json'), JSON.stringify({pid: process.pid, startedAt, localURL: 'http://127.0.0.1:' + gatewayPort, tailscaleURLs: [...listeners.keys()].filter(ip => ip !== '127.0.0.1').map(ip => 'http://' + ip + ':' + gatewayPort)}, null, 2));
  const status = () => ({ready: true, mode: 'local_database_snapshot', startedAt, autoSync: false, documentation: '/bridge/docs', messageQuery: {path: '/api/messages', parameter: 'conversation', idSource: '/api/conversations items[].id', urlEncode: true}, tailscaleAddresses: [...listeners.keys()].filter(ip => ip !== '127.0.0.1'), supportedQueries: ['/api/conversations', '/api/messages', '/api/search', '/api/context', '/api/message']});
  async function bind(address) {
    if (listeners.has(address) || pending.has(address)) return;
    pending.add(address);
    const gateway = createGateway({token, upstreamPort, getStatus: status, readerInstructions});
    try {
      await new Promise((resolve, reject) => {gateway.once('error', reject); gateway.listen(gatewayPort, address, resolve);});
      listeners.set(address, gateway);
      persistRuntime();
      console.log(JSON.stringify({time: new Date().toISOString(), event: 'listening', address, port: gatewayPort}));
    } finally { pending.delete(address); }
  }
  await bind('127.0.0.1');
  async function updateTailscale() {
    const active = new Set(tailscaleAddresses());
    for (const [address, server] of listeners) {
      if (address !== '127.0.0.1' && !active.has(address)) {server.close(); listeners.delete(address); persistRuntime();}
    }
    for (const address of active) await bind(address);
  }
  const poll = setInterval(() => updateTailscale().catch(error => console.error(JSON.stringify({time: new Date().toISOString(), event: 'tailscale_bind_failed', code: error.code || error.name}))), 5000);
  await updateTailscale();
  const shutdown = () => {clearInterval(poll); for (const server of listeners.values()) server.close(); backend.close(); setTimeout(() => process.exit(0), 2000).unref();};
  process.once('SIGINT', shutdown); process.once('SIGTERM', shutdown);
}
if (require.main === module) main().catch(error => {console.error(JSON.stringify({event: 'startup_failed', code: error.code || error.name})); process.exit(1);});
module.exports = {createGateway};
