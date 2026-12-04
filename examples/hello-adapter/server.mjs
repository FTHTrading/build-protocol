// Reference adapter for the build-protocol P3 contract.
// Implements GET /health, GET /capabilities and POST /execute with no dependencies.
// Run: PORT=8080 node server.mjs   (PowerShell: $env:PORT=8080; node server.mjs)
// BAD_HEALTH=1 drops a required field from /health, which verify.ps1 must reject.
import http from 'node:http';

const SERVICE = 'hello-adapter';
const VERSION = '1.0.0';
const started = Date.now();
const port = Number(process.env.PORT || 8080);

const ACTIONS = {
  echo: {
    description: 'Returns the payload it was given.',
    side_effects: 'read_only',
    input_schema: { type: 'object' },
    run: (payload) => payload,
  },
};

function send(res, code, body) {
  res.writeHead(code, { 'content-type': 'application/json' });
  res.end(JSON.stringify(body));
}

function readJson(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (c) => {
      data += c;
      if (data.length > 1_000_000) reject(new Error('body too large'));
    });
    req.on('end', () => {
      try { resolve(data ? JSON.parse(data) : {}); } catch (e) { reject(e); }
    });
  });
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    const body = {
      status: 'ok',
      service: SERVICE,
      version: VERSION,
      uptime_sec: (Date.now() - started) / 1000,
      timestamp: new Date().toISOString(),
    };
    if (process.env.BAD_HEALTH === '1') delete body.version;
    return send(res, 200, body);
  }
  if (req.method === 'GET' && req.url === '/capabilities') {
    return send(res, 200, {
      service: SERVICE,
      contract_version: '1.0.0',
      actions: Object.entries(ACTIONS).map(([name, a]) => ({
        name, description: a.description, side_effects: a.side_effects, input_schema: a.input_schema,
      })),
    });
  }
  if (req.method === 'POST' && req.url === '/execute') {
    const t0 = Date.now();
    let body;
    try { body = await readJson(req); } catch {
      return send(res, 400, { ok: false, req_id: 'REQ-0', trace_id: 'invalid-json', duration_ms: 0,
        error: { code: 'bad_json', message: 'Body is not valid JSON', retryable: false } });
    }
    const { req_id, trace_id, action, payload, dry_run } = body;
    const fail = (code, message) => send(res, 400, {
      ok: false, req_id: /^REQ-[0-9]+$/.test(req_id ?? '') ? req_id : 'REQ-0',
      trace_id: typeof trace_id === 'string' && trace_id.length >= 8 ? trace_id : 'invalid-trace',
      duration_ms: Date.now() - t0, error: { code, message, retryable: false },
    });
    if (!/^REQ-[0-9]+$/.test(req_id ?? '')) return fail('bad_req_id', 'req_id must match REQ-<n>');
    if (typeof trace_id !== 'string' || trace_id.length < 8) return fail('bad_trace_id', 'trace_id must be 8+ chars');
    const a = ACTIONS[action];
    if (!a) return fail('unknown_action', `Unknown action: ${action}`);
    if (typeof payload !== 'object' || payload === null) return fail('bad_payload', 'payload must be an object');
    return send(res, 200, {
      ok: true, req_id, trace_id, duration_ms: Date.now() - t0,
      result: dry_run ? { dry_run: true } : a.run(payload), error: null,
    });
  }
  send(res, 404, { error: 'not found' });
});

server.listen(port, '127.0.0.1', () => {
  console.log(`${SERVICE} listening on http://127.0.0.1:${port}`);
});
