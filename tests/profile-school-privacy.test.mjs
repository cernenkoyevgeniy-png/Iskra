import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const read = (path) => readFile(new URL('../' + path, import.meta.url), 'utf8');

test('profile editor never writes school or class fields', async () => {
  const page = await read('src/components/ProfilePage.tsx');
  const profiles = await read('src/lib/profiles.ts');
  const types = await read('src/lib/types.ts');

  assert.doesNotMatch(page, /setSchool|setGrade|setShowSchool/);
  assert.doesNotMatch(page, /school:\s*school|grade:\s*grade|show_school:\s*showSchool/);
  assert.doesNotMatch(profiles, /'school'|'grade'|'show_school'/);
  assert.doesNotMatch(types, /school: string|grade: string|show_school: boolean/);
});

test('existing profile relationships do not reveal school or class data', async () => {
  const sql = await read('supabase/migrations/20261224101000_preserve_existing_relationship_profile_access.sql');
  assert.match(sql, /'school', NULL::text/);
  assert.match(sql, /'grade', NULL::text/);
  assert.match(sql, /'show_school', false/);
  assert.match(sql, /has_existing_relationship/);
});
