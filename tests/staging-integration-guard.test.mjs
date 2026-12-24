import test from 'node:test';
import assert from 'node:assert/strict';
import {
  isAllowedStagingSupabaseTarget,
  PRODUCTION_SUPABASE_PROJECT_REF,
} from './integration/staging-target.mjs';

const STAGING_REF = 'abcdefghijklmnopqrst';

test('accepts only the exact HTTPS URL for a separately identified staging project', () => {
  assert.equal(
    isAllowedStagingSupabaseTarget('https://' + STAGING_REF + '.supabase.co', STAGING_REF),
    true,
  );
});

test('rejects the connected Iskra project even when supplied as the staging ref', () => {
  assert.equal(
    isAllowedStagingSupabaseTarget(
      'https://' + PRODUCTION_SUPABASE_PROJECT_REF + '.supabase.co',
      PRODUCTION_SUPABASE_PROJECT_REF,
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
