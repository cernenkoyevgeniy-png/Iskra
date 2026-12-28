import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const config = JSON.parse(await readFile(
  new URL('../vercel.json', import.meta.url),
  'utf8',
));

test('Vercel response headers include a restrictive baseline and CSP', () => {
  const headers = config.headers.find((entry) => entry.source === '/(.*)')?.headers ?? [];
  const values = new Map(headers.map((entry) => [entry.key.toLowerCase(), entry.value]));
  const csp = values.get('content-security-policy') ?? '';

  assert.equal(values.get('x-content-type-options'), 'nosniff');
  assert.equal(values.get('x-frame-options'), 'DENY');
  assert.equal(values.get('referrer-policy'), 'strict-origin-when-cross-origin');
  assert.match(csp, /default-src 'self'/);
  assert.match(csp, /script-src 'self'/);
  assert.match(csp, /object-src 'none'/);
  assert.match(csp, /frame-ancestors 'none'/);
  assert.match(csp, /style-src 'self' 'unsafe-inline'/);
  assert.match(csp, /font-src 'self' data:/);
  assert.doesNotMatch(csp, /fonts\\.googleapis\\.com|fonts\\.gstatic\\.com/);

  const connectSrc = csp.match(/(?:^|;\\s*)connect-src\\s+([^;]+)/)?.[1] ?? '';
  assert.match(connectSrc, /'self'/);
  assert.match(connectSrc, /https:\\/\\/exvtakhkwvfqhdsuajzk\\.supabase\\.co/);
  assert.match(connectSrc, /wss:\\/\\/exvtakhkwvfqhdsuajzk\\.supabase\\.co/);
  assert.match(connectSrc, /https:\\/\\/gukdrvrqjcffgtyzaqpn\\.supabase\\.co/);
  assert.match(connectSrc, /wss:\\/\\/gukdrvrqjcffgtyzaqpn\\.supabase\\.co/);
  assert.doesNotMatch(connectSrc, /(?:^|\\s)https:?(?:\\s|$)/);
  assert.doesNotMatch(connectSrc, /(?:^|\\s)wss:?(?:\\s|$)/);
});
