import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const component = await readFile(new URL('../src/components/GroupsPage.tsx', import.meta.url), 'utf8');

test('invitation tab remains available after the final invitation is handled', () => {
  assert.match(component, /onClick=\{\(\) => setView\('invites'\)\}/);
  assert.match(component, /\{invitations\.length > 0 && \([\s\S]*?<span className="rounded-full bg-spark-500/);
  assert.equal(/\{invitations\.length > 0 && \(\s*<button/.test(component), false);
});

test('accepting or declining an invitation waits for the server list refresh', () => {
  const handlers = component.slice(component.indexOf('function InvitationsView('));
  assert.equal((handlers.match(/await onRespond\(\);/g) ?? []).length, 2);
  assert.match(handlers, /await acceptInvitation\(id\);\s*await onRespond\(\);/);
  assert.match(handlers, /await declineInvitation\(id\);\s*await onRespond\(\);/);
  assert.match(handlers, /disabled=\{busy !== null\}/);
});

test('joining a discovered group refreshes the authoritative server count', () => {
  const discover = component.slice(component.indexOf('function DiscoverView('), component.indexOf('function mergeGroupMessage('));
  assert.match(discover, /await joinGroup\(groupId\);\s*\/\/ Re-read server state[\s\S]*?await search\(\);/);
  assert.equal(discover.includes('member_count: g.member_count + 1'), false);
});

test('async group refresh callbacks complete before their action handler finishes', () => {
  assert.match(component, /onJoined: \(\) => Promise<void> \| void/);
  assert.match(component, /await onJoined\(\)/);
  assert.match(component, /onRefresh: \(\) => Promise<void> \| void/);
  assert.match(component, /onInvited: \(\) => Promise<void> \| void/);
});
