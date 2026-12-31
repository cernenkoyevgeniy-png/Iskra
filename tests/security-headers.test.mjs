import test from 'node:test';
import assert from 'node:assert/strict';
import { createVercelConfig } from '../scripts/vercelConfig.mjs';

const STAGING_URL = 'https://gukdrvrqjcffgtyzaqpn.supabase.co';
const PRODUCTION_URL = 'https://exvtakhkwvfqhdsuajzk.supabase.co';

function securityHeaders(supabaseUrl) {
  const config = createVercelConfig(supabaseUrl);
  const headers = config.headers.find((entry) => entry.source === '/(.*)')?.headers ?? [];
  return new Map(headers.map((entry) => [entry.key.toLowerCase(), entry.value]));
}

function directive(csp, name) {
  const entry = csp.split(';').map((part) => part.trim()).find((part) => part.startsWith(name + ' '));
  return entry ? entry.slice(name.length).trim() : '';
}

test('Vercel response headers retain the restrictive baseline and CSP', () => {
  const values = securityHeaders(STAGING_URL);
  const csp = values.get('content-security-policy') ?? '';

  assert.equal(values.get('x-content-type-options'), 'nosniff');
  assert.equal(values.get('x-frame-options'), 'DENY');
  assert.equal(values.get('referrer-policy'), 'strict-origin-when-cross-origin');
  assert.equal(values.get('permissions-policy'), 'camera=(), microphone=(), geolocation=()');
  assert.equal(values.get('strict-transport-security'), 'max-age=31536000');
  assert.match(csp, /default-src 'self'/);
  assert.match(csp, /script-src 'self'/);
  assert.match(csp, /object-src 'none'/);
  assert.match(csp, /frame-ancestors 'none'/);
  assert.match(csp, /style-src 'self' 'unsafe-inline'/);
  assert.match(csp, /font-src 'self' data:/);
  assert.doesNotMatch(csp, /fonts\.googleapis\.com|fonts\.gstatic\.com/);
});

test('Preview CSP permits the isolated staging Supabase project only', () => {
  const csp = securityHeaders(STAGING_URL).get('content-security-policy') ?? '';
  const connectSrc = directive(csp, 'connect-src');
  const imgSrc = directive(csp, 'img-src');

  assert.match(connectSrc, /'self'/);
  assert.ok(connectSrc.includes(STAGING_URL));
  assert.ok(connectSrc.includes('wss://gukdrvrqjcffgtyzaqpn.supabase.co'));
  assert.ok(!connectSrc.includes(PRODUCTION_URL));
  assert.ok(!connectSrc.includes('wss://exvtakhkwvfqhdsuajzk.supabase.co'));
  assert.ok(!connectSrc.split(/\s+/).includes('https:'));
  assert.ok(!connectSrc.split(/\s+/).includes('wss:'));

  assert.deepEqual(imgSrc.split(/\s+/), ["'self'", 'data:', 'blob:', STAGING_URL]);
  assert.ok(!imgSrc.includes(PRODUCTION_URL));
  assert.ok(!imgSrc.split(/\s+/).includes('https:'));
});

test('Production CSP permits the shared Supabase project only', () => {
  const csp = securityHeaders(PRODUCTION_URL).get('content-security-policy') ?? '';
  const connectSrc = directive(csp, 'connect-src');
  const imgSrc = directive(csp, 'img-src');

  assert.ok(connectSrc.includes(PRODUCTION_URL));
  assert.ok(connectSrc.includes('wss://exvtakhkwvfqhdsuajzk.supabase.co'));
  assert.ok(!connectSrc.includes(STAGING_URL));
  assert.ok(!connectSrc.includes('wss://gukdrvrqjcffgtyzaqpn.supabase.co'));

  assert.deepEqual(imgSrc.split(/\s+/), ["'self'", 'data:', 'blob:', PRODUCTION_URL]);
  assert.ok(!imgSrc.includes(STAGING_URL));
  assert.ok(!imgSrc.split(/\s+/).includes('https:'));
});

test('CSP generation rejects missing, non-HTTPS and non-Supabase origins', () => {
  for (const invalid of [
    undefined,
    '',
    'http://gukdrvrqjcffgtyzaqpn.supabase.co',
    'https://supabase.co',
    'https://gukdrvrqjcffgtyzaqpn.supabase.co.evil.example',
    'https://gukdrvrqjcffgtyzaqpn.supabase.co/path',
    'https://user@gukdrvrqjcffgtyzaqpn.supabase.co',
    'https://gukdrvrqjcffgtyzaqpn.supabase.co?redirect=example',
  ]) {
    assert.throws(() => createVercelConfig(invalid));
  }
});
