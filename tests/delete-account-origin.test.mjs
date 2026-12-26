import test from 'node:test';
import assert from 'node:assert/strict';
import { isAllowedOrigin, parseAllowedOrigins } from '../supabase/functions/delete-account/origin-allowlist.mjs';

const defaults = [
  'https://iskra-audit-preview.vercel.app',
  'https://iskra-audit-preview-git-iskra-visual-polish-2026-12-24-iskra15.vercel.app',
  'https://iskra-audit-preview-git-iskra-local-supabase-ci-f47f60-iskra15.vercel.app',
];

test('only the exact configured app origin is allowed by default', () => {
  const allowed = parseAllowedOrigins('', defaults);

  assert.equal(isAllowedOrigin('https://iskra-audit-preview.vercel.app', allowed), true);
  assert.equal(isAllowedOrigin('https://iskra-audit-preview-git-iskra-visual-polish-2026-12-24-iskra15.vercel.app', allowed), true);
  assert.equal(isAllowedOrigin('https://iskra-audit-preview-git-iskra-local-supabase-ci-f47f60-iskra15.vercel.app', allowed), true);
  assert.equal(isAllowedOrigin('https://iskra-audit-preview-git-feature-iskra15.vercel.app', allowed), false);
  assert.equal(isAllowedOrigin('https://iskra-audit-preview-git-main-iskra15.vercel.app', allowed), false);
  assert.equal(isAllowedOrigin('https://another-site.example', allowed), false);
});

test('additional origins must be explicit canonical HTTPS origins', () => {
  const allowed = parseAllowedOrigins(
    'https://preview.example.com,http://localhost:5173,https://evil.example/path,https://user:pass@bad.example,https://bad.example?x=1',
    defaults,
  );

  assert.equal(isAllowedOrigin('https://preview.example.com', allowed), true);
  assert.equal(isAllowedOrigin('http://localhost:5173', allowed), true);
  assert.equal(isAllowedOrigin('https://evil.example', allowed), false);
  assert.equal(isAllowedOrigin('https://user:pass@bad.example', allowed), false);
  assert.equal(isAllowedOrigin('https://bad.example', allowed), false);
});

test('non-canonical, malformed and non-local HTTP origins are rejected', () => {
  const allowed = parseAllowedOrigins('', defaults);

  assert.equal(isAllowedOrigin('https://iskra-audit-preview.vercel.app/', allowed), false);
  assert.equal(isAllowedOrigin('http://iskra-audit-preview.vercel.app', allowed), false);
  assert.equal(isAllowedOrigin('not-an-origin', allowed), false);
});

test('missing Origin remains available to non-browser clients; authentication stays mandatory', () => {
  const allowed = parseAllowedOrigins('', defaults);
  assert.equal(isAllowedOrigin(null, allowed), true);
});
