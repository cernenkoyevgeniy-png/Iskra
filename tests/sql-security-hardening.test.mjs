import test from 'node:test';
import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';

const migrationRoot = new URL('../supabase/migrations/', import.meta.url);
const migrationFiles = (await readdir(migrationRoot))
  .filter((name) => /^202612(?:24|26)\d+.*\.sql$/.test(name))
  .sort();
const migrations = await Promise.all(migrationFiles.map(async (name) => ({
  name,
  sql: await readFile(new URL(name, migrationRoot), 'utf8'),
})));

const functionPattern = /CREATE(?: OR REPLACE)? FUNCTION\s+([a-z0-9_."]+)\s*\([\s\S]*?\)\s*RETURNS[\s\S]*?\bAS\s+(\$[a-z0-9_]*\$)[\s\S]*?\2;/gi;
const functions = migrations.flatMap(({ name, sql }) =>
  [...sql.matchAll(functionPattern)].map((match) => ({
    migration: name,
    name: match[1].toLowerCase(),
    body: match[0],
  })),
);

test('all added match migration functions are covered by the SQL security scanner', () => {
  const declared = migrations.reduce(
    (count, migration) => count + (migration.sql.match(/CREATE(?: OR REPLACE)? FUNCTION/gi) ?? []).length,
    0,
  );
  assert.ok(migrationFiles.length >= 10, 'expected the complete Iskra Sport migration set');
  assert.equal(functions.length, declared, 'every CREATE FUNCTION must be parsed by the scanner');
  assert.ok(functions.length >= 70, 'expected a meaningful migration function inventory');
});

test('every SECURITY DEFINER function pins an empty search_path', () => {
  const definers = functions.filter(({ body }) => /SECURITY\s+DEFINER/i.test(body));
  assert.ok(definers.length >= 50, 'expected to inspect private privileged RPC implementations');
  // PostgreSQL accepts both SET search_path = '' and SET search_path TO ''.
  const unsafe = definers.filter(({ body }) => !/SET\s+search_path\s*(?:=|TO)\s*''/i.test(body));
  assert.deepEqual(unsafe.map(({ migration, name }) => ({ migration, name })), []);
});

test('public RPC wrappers are SECURITY INVOKER, never SECURITY DEFINER', () => {
  // This one public-schema function is an internal service-role-only helper,
  // not a browser RPC. It exists so the authenticated Edge Function can query
  // the retention paths through PostgREST with its service-role key.
  const publicFunctions = functions.filter(({ name }) =>
    name.startsWith('public.')
    && name !== 'public.list_account_deletion_protected_media_paths',
  );
  assert.ok(publicFunctions.length >= 20, 'expected the public RPC wrapper inventory');
  const unsafe = publicFunctions.filter(({ body }) =>
    /SECURITY\s+DEFINER/i.test(body) || !/SECURITY\s+INVOKER/i.test(body),
  );
  assert.deepEqual(unsafe.map(({ migration, name }) => ({ migration, name })), []);
});


test('the account-deletion evidence helper is service-role-only, not a browser RPC', () => {
  const helper = functions.find(({ name }) =>
    name === 'public.list_account_deletion_protected_media_paths'
  );
  assert.ok(helper, 'the internal evidence-retention helper must exist');
  assert.ok(helper.body.includes('SECURITY DEFINER'));
  assert.ok(helper.body.includes("SET search_path = ''"));
  assert.ok(allMigrationSql.includes('REVOKE ALL ON FUNCTION public.list_account_deletion_protected_media_paths()\\n  FROM PUBLIC, anon, authenticated;'));
  assert.ok(allMigrationSql.includes('GRANT EXECUTE ON FUNCTION public.list_account_deletion_protected_media_paths()\\n  TO service_role;'));
});

test('new media bucket is private and constrained to small JPEG uploads', () => {
  const mediaMigration = migrations.find(({ name }) =>
    name.includes('match_images_and_comment_photo_moderation'),
  );
  assert.ok(mediaMigration, 'match media bucket migration must be present');
  assert.match(mediaMigration.sql, /INSERT INTO storage\.buckets[\s\S]*?'match-media'[\s\S]*?false[\s\S]*?2097152[\s\S]*?ARRAY\['image\/jpeg'\]/i);
  assert.match(mediaMigration.sql, /CREATE POLICY[\s\S]*?match_media_read_scoped[\s\S]*?ON storage\.objects/i);
});


const allMigrationSql = migrations.map(({ sql }) => sql).join('\n');

function escapeRegex(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

test('private SECURITY DEFINER functions revoke default client execution', () => {
  const privileged = functions.filter(({ name, body }) =>
    name.startsWith('private.') && /SECURITY\s+DEFINER/i.test(body),
  );
  assert.ok(privileged.length >= 50, 'expected the private privileged function inventory');

  const missingRevokes = privileged.filter(({ name }) => {
    const escaped = escapeRegex(name);
    return !new RegExp(
      `REVOKE\\s+ALL\\s+ON\\s+FUNCTION\\s+${escaped}\\s*\\(`,
      'i',
    ).test(allMigrationSql);
  });
  assert.deepEqual(missingRevokes.map(({ migration, name }) => ({ migration, name })), []);
});

test('public RPC wrappers revoke public defaults and grant only authenticated execution', () => {
  const publicFunctions = functions.filter(({ name }) =>
    name.startsWith('public.')
    && name !== 'public.list_account_deletion_protected_media_paths',
  );
  assert.ok(publicFunctions.length >= 30, 'expected the public RPC wrapper inventory');

  const missingGrants = publicFunctions.filter(({ name }) => {
    const escaped = escapeRegex(name);
    const revoke = new RegExp(
      `REVOKE\\s+ALL\\s+ON\\s+FUNCTION\\s+${escaped}\\s*\\([^;]*?\\)\\s+FROM\\s+PUBLIC\\s*,\\s*anon`,
      'i',
    );
    const grant = new RegExp(
      `GRANT\\s+EXECUTE\\s+ON\\s+FUNCTION\\s+${escaped}\\s*\\([^;]*?\\)\\s+TO\\s+authenticated`,
      'i',
    );
    return !revoke.test(allMigrationSql) || !grant.test(allMigrationSql);
  });
  assert.deepEqual(missingGrants.map(({ migration, name }) => ({ migration, name })), []);
});

test('every newly created sports table enables RLS and denies direct client table privileges', () => {
  const tableNames = [...allMigrationSql.matchAll(
    /CREATE TABLE(?: IF NOT EXISTS)?\s+((?:public|private)\.[a-z0-9_."]+)/gi,
  )].map((match) => match[1].replace(/"/g, '').toLowerCase());
  const uniqueTables = [...new Set(tableNames)];
  assert.ok(uniqueTables.length >= 8, 'expected the sports and moderation table inventory');

  const unprotected = uniqueTables.filter((table) => {
    const escaped = escapeRegex(table);
    const rls = new RegExp(
      `ALTER\\s+TABLE\\s+${escaped}\\s+ENABLE\\s+ROW\\s+LEVEL\\s+SECURITY`,
      'i',
    );
    const revoke = new RegExp(
      `REVOKE\\s+ALL\\s+ON\\s+TABLE\\s+${escaped}\\s+FROM\\s+PUBLIC\\s*,\\s*anon\\s*,\\s*authenticated`,
      'i',
    );
    return !rls.test(allMigrationSql) || !revoke.test(allMigrationSql);
  });
  assert.deepEqual(unprotected, []);

  const directClientGrants = [...allMigrationSql.matchAll(
    /GRANT\s+[^;]+?\s+ON\s+TABLE\s+((?:public|private)\.[a-z0-9_."]+)[^;]+?\s+TO\s+(?:PUBLIC|anon|authenticated)\b/gi,
  )].map((match) => match[1]);
  assert.deepEqual(directClientGrants, []);
});

test('event publication defaults closed until a verified adult operator is enabled', () => {
  const eventMigration = migrations.find(({ name }) =>
    name.includes('create_supervised_events'),
  );
  assert.ok(eventMigration, 'supervised event schema migration must be present');
  assert.match(eventMigration.sql, /operator_verified\s+boolean\s+NOT\s+NULL\s+DEFAULT\s+false/i);
  assert.match(eventMigration.sql, /publishing_enabled\s+boolean\s+NOT\s+NULL\s+DEFAULT\s+false/i);
  assert.match(eventMigration.sql, /NOT\s+publishing_enabled\s+OR\s*\(operator_user_id\s+IS\s+NOT\s+NULL\s+AND\s+operator_verified\)/i);
  assert.match(eventMigration.sql, /IF\s+NOT\s+EXISTS\s*\([\s\S]{0,500}?operator_verified\s*=\s*true[\s\S]{0,180}?publishing_enabled\s*=\s*true/i);
});
