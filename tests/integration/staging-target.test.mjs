import test from 'node:test';
import assert from 'node:assert/strict';
import {
  isAllowedLocalSupabaseTarget,
  isAllowedStagingSupabaseTarget,
} from './staging-target.mjs';

test('local integration accepts only the default loopback Supabase API', () => {
  assert.equal(isAllowedLocalSupabaseTarget('http://127.0.0.1:54321'), true);
  assert.equal(isAllowedLocalSupabaseTarget('http://localhost:54321/'), true);
  assert.equal(isAllowedLocalSupabaseTarget('https://127.0.0.1:54321'), false);
  assert.equal(isAllowedLocalSupabaseTarget('http://127.0.0.1:54322'), false);
  assert.equal(isAllowedLocalSupabaseTarget('http://127.0.0.1:54321/path'), false);
  assert.equal(isAllowedLocalSupabaseTarget('http://127.0.0.1:54321/?x=1'), false);
  assert.equal(isAllowedLocalSupabaseTarget('http://user:pass@127.0.0.1:54321'), false);
  assert.equal(isAllowedLocalSupabaseTarget('https://example.supabase.co'), false);
  assert.equal(isAllowedLocalSupabaseTarget('http://127.0.0.1.evil:54321'), false);
});

test('remote integration accepts only the created Iskra-staging project', () => {
  assert.equal(
    isAllowedStagingSupabaseTarget(
      'https://gukdrvrqjcffgtyzaqpn.supabase.co',
      'gukdrvrqjcffgtyzaqpn',
    ),
    true,
  );
  assert.equal(
    isAllowedStagingSupabaseTarget(
      'https://exvtakhkwvfqhdsuajzk.supabase.co',
      'exvtakhkwvfqhdsuajzk',
    ),
    false,
  );
  assert.equal(
    isAllowedStagingSupabaseTarget(
      'https://abcdefghijklmnopqrst.supabase.co',
      'abcdefghijklmnopqrst',
    ),
    false,
  );
  assert.equal(
    isAllowedStagingSupabaseTarget(
      'https://gukdrvrqjcffgtyzaqpn.supabase.co',
      'abcdefghijklmnopqrst',
    ),
    false,
  );
});
