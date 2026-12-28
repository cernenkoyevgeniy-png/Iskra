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


test('hosted staging config audit is read-only and blocks missing Auth/schema protections', () => {
  assert.ok(workflow.includes('staging-config-audit:'));
  assert.ok(workflow.includes('needs: [verify, local-database]'));
  assert.ok(workflow.includes('ISKRA_STAGING_PUBLISHABLE_KEY: ${{ vars.ISKRA_STAGING_PUBLISHABLE_KEY }}'));
  assert.equal(workflow.includes('ISKRA_STAGING_PUBLISHABLE_KEY: ${{ secrets.ISKRA_TEST_SUPABASE_ANON_KEY }}'), false);
  assert.equal(workflow.includes('ISKRA_TEST_SUPABASE_ANON_KEY: ${{ secrets.ISKRA_TEST_SUPABASE_ANON_KEY }}'), false);
  assert.ok(workflow.includes("new URL('/auth/v1/settings', baseUrl)"));
  assert.ok(workflow.includes('authSettings?.disable_signup !== true'));
  assert.ok(workflow.includes("'Accept-Profile': 'private'"));
  assert.ok(workflow.includes("schemaResponse.status !== 406 || schemaPayload?.code !== 'PGRST106'"));
  assert.ok(workflow.includes('needs: [verify, local-database, staging-config-audit]'));
});
