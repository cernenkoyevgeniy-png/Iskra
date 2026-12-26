import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { isAllowedOrigin, parseAllowedOrigins } from '../supabase/functions/delete-account/origin-allowlist.mjs';

const functionSource = await readFile(new URL('../supabase/functions/delete-account/index.ts', import.meta.url), 'utf8');

test('an unconfigured environment fails closed for browser origins', () => {
  const allowed = parseAllowedOrigins('', []);

  assert.equal(allowed.size, 0);
  assert.equal(isAllowedOrigin('https://iskra-audit-preview.vercel.app', allowed), false);
  assert.equal(isAllowedOrigin('https://iskra-audit-preview-git-iskra-visual-polish-2026-12-24-iskra15.vercel.app', allowed), false);
  assert.equal(isAllowedOrigin('https://iskra-audit-preview-git-iskra-local-supabase-ci-f47f60-iskra15.vercel.app', allowed), false);
  assert.equal(isAllowedOrigin('https://another-site.example', allowed), false);
});

test('only exact origins explicitly configured for this environment are allowed', () => {
  const allowed = parseAllowedOrigins(
    'https://preview.example.com,http://localhost:5173',
    [],
  );

  assert.equal(isAllowedOrigin('https://preview.example.com', allowed), true);
  assert.equal(isAllowedOrigin('http://localhost:5173', allowed), true);
  assert.equal(isAllowedOrigin('https://preview.example.com/', allowed), false);
  assert.equal(isAllowedOrigin('https://preview.example.com.evil.example', allowed), false);
  assert.equal(isAllowedOrigin('https://evil.example/path', allowed), false);
  assert.equal(isAllowedOrigin('https://user:pass@bad.example', allowed), false);
  assert.equal(isAllowedOrigin('https://bad.example?x=1', allowed), false);
});

test('non-canonical, malformed and non-local HTTP origins are rejected', () => {
  const allowed = parseAllowedOrigins('https://preview.example.com', []);

  assert.equal(isAllowedOrigin('https://preview.example.com/', allowed), false);
  assert.equal(isAllowedOrigin('http://preview.example.com', allowed), false);
  assert.equal(isAllowedOrigin('not-an-origin', allowed), false);
});

test('missing Origin remains available to non-browser clients; authentication stays mandatory', () => {
  const allowed = parseAllowedOrigins('', []);
  assert.equal(isAllowedOrigin(null, allowed), true);
});

test('the Edge Function uses only explicitly configured environment origins', () => {
  assert.match(functionSource, /Deno\.env\.get\("APP_ALLOWED_ORIGINS"\) \?\? ""/);
  assert.match(functionSource, /parseAllowedOrigins\([\s\S]*,\s*\[\s*\],\s*\)/);
  assert.doesNotMatch(functionSource, /iskra-audit-preview/);
});
