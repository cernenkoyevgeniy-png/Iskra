import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const workflow = await readFile(
  new URL('../.github/workflows/ci.yml', import.meta.url),
  'utf8',
);
const auth = await readFile(
  new URL('../src/components/AuthScreen.tsx', import.meta.url),
  'utf8',
);

test('feature pull requests run CI without duplicate push-triggered runs', () => {
  assert.match(workflow, /push:\s*\n\s+branches:\s*\[main\]/);
  assert.match(workflow, /pull_request:\s*\n\s+branches:\s*\[main, 'iskra\/\*\*'\]/);
});

test('full dependency audit fails closed on invalid output and moderate-or-higher advisories', () => {
  assert.match(workflow, /failing closed/);
  assert.match(workflow, /\['moderate', 'high', 'critical'\]/);
  assert.match(workflow, /process\.exitCode = 1/);
  assert.match(workflow, /npm audit --omit=dev --audit-level=moderate/);
});

test('client authentication UI does not expose a public sign-up path', () => {
  assert.match(auth, /supabase\.auth\.signInWithPassword\(/);
  assert.doesNotMatch(auth, /supabase\.auth\.signUp\s*\(/);
  assert.match(auth, /Новая регистрация временно закрыта/);
});
