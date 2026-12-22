import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const config = JSON.parse(
  await readFile(new URL('../vercel.json', import.meta.url), 'utf8'),
);

test('the protected admin route is served by the SPA entry point', () => {
  assert.ok(
    config.rewrites?.some((rule) => rule.source === '/admin' && rule.destination === '/'),
    'Vercel must rewrite /admin to the SPA entry point',
  );
});

test('security headers are configured on every Vercel route', () => {
  const rule = config.headers?.find((item) => item.source === '/(.*)');
  assert.ok(rule, 'A catch-all security header rule must exist');

  const headers = new Map(rule.headers.map(({ key, value }) => [key.toLowerCase(), value]));
  assert.equal(headers.get('x-content-type-options'), 'nosniff');
  assert.equal(headers.get('x-frame-options'), 'DENY');
  assert.equal(headers.get('referrer-policy'), 'strict-origin-when-cross-origin');
  assert.equal(headers.get('permissions-policy'), 'camera=(), microphone=(), geolocation=()');
  assert.equal(headers.get('strict-transport-security'), 'max-age=31536000');
});
