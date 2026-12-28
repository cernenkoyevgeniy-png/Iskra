import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const service = await readFile(new URL('../src/lib/groups.ts', import.meta.url), 'utf8');
const component = await readFile(new URL('../src/components/GroupsPage.tsx', import.meta.url), 'utf8');
const policy = await readFile(
  new URL('../supabase/migrations/20261224100000_prevent_group_creator_removal_and_repair_orphans.sql', import.meta.url),
  'utf8',
);

test('member removal confirms a row was actually removed instead of treating RLS no-op as success', () => {
  const removal = service.slice(service.indexOf('export async function removeGroupMember'), service.indexOf('export async function setGroupAdmin'));
  assert.match(removal, /\.select\('user_id'\)\s*\.maybeSingle\(\)/);
  assert.match(removal, /if \(!data\)[\s\S]*throw new Error/);
});

test('group UI disables the action that database policy forbids for the creator', () => {
  assert.match(component, /disabled=\{busyAction !== null \|\| m\.user_id === group\.created_by\}/);
  assert.match(component, /m\.user_id === group\.created_by \? 'Нельзя исключить создателя сообщества'/);
});

test('admin-role changes confirm that a membership row was actually updated', () => {
  const update = service.slice(service.indexOf('export async function setGroupAdmin'), service.indexOf('export async function leaveGroup'));
  assert.match(update, /\.update\(\{ is_admin: isAdmin \}\)[\s\S]*?\.select\('user_id'\)\s*\.maybeSingle\(\)/);
  assert.match(update, /if \(!data\)[\s\S]*throw new Error/);
});

test('database RLS explicitly protects the group creator from direct member removal', () => {
  assert.match(policy, /CREATE POLICY gm_delete_self_or_admin/);
  assert.match(policy, /g\.created_by = group_members\.user_id/);
});
