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

test('feature pull requests run CI and only explicitly gated staging branches can deploy migrations', () => {
  const pushBranches = workflow.match(/push:\s*\n\s+branches:\s*\[([^\]]+)\]/)?.[1] ?? '';
  assert.ok(pushBranches.includes("'iskra/audit-remediation-2026-12-27'"), 'retain the reviewed staging branch');
  assert.ok(pushBranches.includes("'iskra/ui-safety-role-gating-2026-12-31'"), 'include this isolated staging release branch');
  assert.match(workflow, /pull_request:\s*\n\s+branches:\s*\[main, 'iskra\/\*\*'\]/);

  const migrationsJob = workflow.split('  staging-migrations:\n')[1]?.split('\n  staging-edge-functions:\n')[0] ?? '';
  assert.ok(migrationsJob.includes("github.event_name == 'workflow_dispatch'"));
  assert.ok(migrationsJob.includes("github.event_name == 'push'"));
  assert.ok(migrationsJob.includes("github.ref == 'refs/heads/iskra/audit-remediation-2026-12-27'"));
  assert.ok(migrationsJob.includes("github.ref == 'refs/heads/iskra/ui-safety-role-gating-2026-12-31'"));
  assert.ok(migrationsJob.includes("startsWith(github.event.head_commit.message, 'deploy-stage:')"));
  assert.doesNotMatch(migrationsJob, /github\.event_name\s*==\s*'pull_request'/);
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
