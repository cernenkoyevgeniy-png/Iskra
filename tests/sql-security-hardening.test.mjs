import test from 'node:test';
import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';

const migrationRoot = new URL('../supabase/migrations/', import.meta.url);
const migrationFiles = (await readdir(migrationRoot))
  .filter((name) => /^20261224\d+.*\.sql$/.test(name))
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
  const publicFunctions = functions.filter(({ name }) => name.startsWith('public.'));
  assert.ok(publicFunctions.length >= 20, 'expected the public RPC wrapper inventory');
  const unsafe = publicFunctions.filter(({ body }) =>
    /SECURITY\s+DEFINER/i.test(body) || !/SECURITY\s+INVOKER/i.test(body),
  );
  assert.deepEqual(unsafe.map(({ migration, name }) => ({ migration, name })), []);
});

test('new media bucket is private and constrained to small JPEG uploads', () => {
  const mediaMigration = migrations.find(({ name }) =>
    name.includes('match_images_and_comment_photo_moderation'),
  );
  assert.ok(mediaMigration, 'match media bucket migration must be present');
  assert.match(mediaMigration.sql, /INSERT INTO storage\.buckets[\s\S]*?'match-media'[\s\S]*?false[\s\S]*?2097152[\s\S]*?ARRAY\['image\/jpeg'\]/i);
  assert.match(mediaMigration.sql, /CREATE POLICY[\s\S]*?match_media_read_scoped[\s\S]*?ON storage\.objects/i);
});
