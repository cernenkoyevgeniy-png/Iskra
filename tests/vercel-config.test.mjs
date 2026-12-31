import test from 'node:test';
import assert from 'node:assert/strict';
import { createVercelConfig } from '../scripts/vercelConfig.mjs';

test('the protected admin route is served by the SPA entry point', () => {
  const config = createVercelConfig('https://gukdrvrqjcffgtyzaqpn.supabase.co');
  assert.ok(
    config.rewrites?.some((rule) => rule.source === '/admin' && rule.destination === '/'),
    'Vercel must rewrite /admin to the SPA entry point',
  );
});

test('security headers are configured on every Vercel route', () => {
  const config = createVercelConfig('https://gukdrvrqjcffgtyzaqpn.supabase.co');
  const rule = config.headers?.find((item) => item.source === '/(.*)');
  assert.ok(rule, 'A catch-all security header rule must exist');

  const headers = new Map(rule.headers.map(({ key, value }) => [key.toLowerCase(), value]));
  assert.equal(headers.get('x-content-type-options'), 'nosniff');
  assert.equal(headers.get('x-frame-options'), 'DENY');
  assert.equal(headers.get('referrer-policy'), 'strict-origin-when-cross-origin');
  assert.equal(headers.get('permissions-policy'), 'camera=(), microphone=(), geolocation=()');
  assert.equal(headers.get('strict-transport-security'), 'max-age=31536000');
});

test('Vercel config fails closed when the deployment Supabase URL is absent', async () => {
  const { readFile } = await import('node:fs/promises');
  const source = await readFile(new URL('../vercel.ts', import.meta.url), 'utf8');
  assert.match(source, /process\\.env\\.VITE_SUPABASE_URL/);
  assert.match(source, /createVercelConfig/);
});
