import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import {
  isAllowedStagingSupabaseTarget,
  CONNECTED_ISKRA_PROJECT_REF,
  REQUIRED_STAGING_PROJECT_REF,
} from './integration/staging-target.mjs';

const STAGING_REF = REQUIRED_STAGING_PROJECT_REF;
const workflow = await readFile(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8');

test('accepts only the exact HTTPS URL for a separately identified staging project', () => {
  assert.equal(
    isAllowedStagingSupabaseTarget('https://' + STAGING_REF + '.supabase.co', STAGING_REF),
    true,
  );
});

test('rejects the connected Iskra project even when declared as the staging target', () => {
  assert.equal(
    isAllowedStagingSupabaseTarget(
      'https://' + CONNECTED_ISKRA_PROJECT_REF + '.supabase.co',
      CONNECTED_ISKRA_PROJECT_REF,
    ),
    false,
  );
});

test('rejects a URL whose host differs from the declared staging project ref', () => {
  assert.equal(
    isAllowedStagingSupabaseTarget('https://anotherprojectref.supabase.co', STAGING_REF),
    false,
  );
});

test('rejects insecure, credential-bearing, ported, or path-modified URLs', () => {
  for (const url of [
    'http://' + STAGING_REF + '.supabase.co',
    'https://user:pass@' + STAGING_REF + '.supabase.co',
    'https://' + STAGING_REF + '.supabase.co:8443',
    'https://' + STAGING_REF + '.supabase.co/rest/v1',
    'https://' + STAGING_REF + '.supabase.co/?apikey=secret',
    'https://' + STAGING_REF + '.supabase.co/#fragment',
  ]) {
    assert.equal(isAllowedStagingSupabaseTarget(url, STAGING_REF), false, url);
  }
});

test('rejects missing or malformed project references', () => {
  for (const ref of ['', 'short', 'abcdefghijklmnopqrstuv', null, undefined]) {
    assert.equal(
      isAllowedStagingSupabaseTarget('https://' + STAGING_REF + '.supabase.co', ref),
      false,
    );
  }
});

const auditJob = workflow.split('  staging-config-audit:\n')[1]?.split('\n  staging-migrations:\n')[0] ?? '';

test('hosted staging config audit is read-only and blocks missing Auth/schema protections', () => {
  assert.ok(auditJob.includes('needs: [verify, local-database]'));
  assert.match(auditJob, /ISKRA_STAGING_PUBLISHABLE_KEY:\s*sb_publishable_[A-Za-z0-9_-]+/);
  assert.ok(auditJob.includes("new URL('/auth/v1/settings', baseUrl)"));
  assert.ok(auditJob.includes('authSettings?.disable_signup !== true'));
  assert.ok(auditJob.includes("'Accept-Profile': 'private'"));
  assert.ok(auditJob.includes("schemaResponse.status !== 406 || schemaPayload?.code !== 'PGRST106'"));
  assert.equal(auditJob.includes('supabase db push'), false);
  assert.equal(auditJob.includes('vars.ISKRA_STAGING_PUBLISHABLE_KEY'), false);
  assert.equal(auditJob.includes('secrets.'), false);
});

const migrationsJob = workflow.split('  staging-migrations:\n')[1]?.split('\n  staging-edge-functions:\n')[0] ?? '';

test('staging migrations read pooler config separately and use only a pinned direct database credential', () => {
  assert.ok(workflow.includes('deploy_staging_migrations:'));
  assert.ok(migrationsJob.includes("github.event_name == 'workflow_dispatch' && inputs.deploy_staging_migrations == true"));
  assert.ok(migrationsJob.includes("startsWith(github.event.head_commit.message, 'deploy-stage:')"));
  const poolerDiscovery = migrationsJob.split('      - name: Verify the fixed staging target')[0] ?? '';
  const directUrlSetup = migrationsJob.split('      - name: Verify the fixed staging target')[1]?.split('      - name: Apply the complete repository migration chain')[0] ?? '';
  const migrationApply = migrationsJob.split('      - name: Apply the complete repository migration chain')[1] ?? '';
  assert.ok(poolerDiscovery.includes('secrets.SUPABASE_ACCESS_TOKEN'));
  assert.ok(poolerDiscovery.includes('/config/database/pooler'));
  assert.ok(poolerDiscovery.includes('curl --fail-with-body'));
  assert.ok(directUrlSetup.includes('secrets.ISKRA_STAGING_DB_PASSWORD'));
  assert.ok(directUrlSetup.includes('gukdrvrqjcffgtyzaqpn'));
  assert.ok(directUrlSetup.includes('db.${ref}.supabase.co:5432/postgres'));
  assert.ok(directUrlSetup.includes("url.searchParams.set('sslmode', 'require')"));
  assert.equal(directUrlSetup.includes('secrets.SUPABASE_ACCESS_TOKEN'), false);
  assert.ok(migrationApply.includes('supabase db push --db-url "$SUPABASE_STAGING_DB_URL" --yes'));
  assert.ok(migrationApply.includes('supabase migration list --db-url "$SUPABASE_STAGING_DB_URL"'));
  assert.equal(migrationApply.includes('SUPABASE_ACCESS_TOKEN'), false);
  assert.equal(migrationsJob.includes('ISKRA_TEST_USER_A_EMAIL'), false);
  assert.equal(migrationsJob.includes('ISKRA_TEST_USER_B_EMAIL'), false);
  assert.equal(migrationsJob.includes('exvtakhkwvfqhdsuajzk'), true);
});

const functionsJob = workflow.split('  staging-edge-functions:\n')[1]?.split('\n  staging-integration:\n')[0] ?? '';

test('staging Edge Functions require exact origins and a configured signed alert receiver', () => {
  assert.ok(functionsJob.includes('inputs.deploy_staging_edge_functions == true'));
  for (const name of [
    'ISKRA_STAGING_APP_ALLOWED_ORIGINS',
    'ISKRA_STAGING_MODERATION_ALERT_WEBHOOK_URL',
    'ISKRA_STAGING_MODERATION_ALERT_WEBHOOK_SECRET',
    'ISKRA_STAGING_MODERATION_ALERT_WEBHOOK_ALLOWED_HOSTS',
  ]) {
    assert.ok(functionsJob.includes(name), name);
  }
  assert.ok(functionsJob.includes('supabase secrets set --project-ref gukdrvrqjcffgtyzaqpn'));
  assert.ok(functionsJob.includes('for function_name in delete-account dispatch-moderation-alerts; do'));
  assert.ok(functionsJob.includes('supabase functions deploy "$function_name"'));
  assert.ok(functionsJob.includes('supabase functions list --project-ref gukdrvrqjcffgtyzaqpn'));
  assert.equal(functionsJob.includes('--prune'), false);
  assert.equal(functionsJob.includes('--no-verify-jwt'), false);
});

const integrationJob = workflow.split('  staging-integration:\n')[1] ?? '';
const supabaseConfig = await readFile(new URL('../supabase/config.toml', import.meta.url), 'utf8');

test('two-account hosted integration remains a separate explicit opt-in', () => {
  assert.ok(integrationJob.includes('inputs.run_staging_integration == true'));
  assert.ok(integrationJob.includes("vars.ISKRA_RUN_INTEGRATION_TESTS == 'true'"));
  assert.ok(integrationJob.includes('ISKRA_TEST_USER_A_EMAIL'));
  assert.ok(integrationJob.includes('ISKRA_TEST_USER_A_PASSWORD'));
  assert.ok(integrationJob.includes('ISKRA_TEST_USER_B_EMAIL'));
  assert.ok(integrationJob.includes('ISKRA_TEST_USER_B_PASSWORD'));
  assert.ok(integrationJob.includes('npm run test:integration'));
  assert.equal(integrationJob.includes('supabase db push'), false);
  assert.match(supabaseConfig, /\[functions\.delete-account\]\s+verify_jwt = true/);
  assert.match(supabaseConfig, /\[functions\.dispatch-moderation-alerts\]\s+verify_jwt = true/);
});
