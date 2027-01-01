import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { isTopDialog, registerDialog } from '../src/lib/dialogStack.mjs';

const read = (path) => readFile(new URL(path, import.meta.url), 'utf8');

function dialogHarness() {
  const documentRef = {
    activeElement: null,
    body: { style: { overflow: 'auto', paddingRight: '6px' } },
    documentElement: { clientWidth: 980 },
    defaultView: { innerWidth: 1000 },
  };
  const makeElement = (parent = null) => ({ parent, isConnected: true, focus() { documentRef.activeElement = this; } });
  const makeDialog = () => {
    const dialog = makeElement();
    dialog.ownerDocument = documentRef;
    dialog.contains = (element) => {
      let node = element;
      while (node) { if (node === dialog) return true; node = node.parent; }
      return false;
    };
    return dialog;
  };
  const outside = makeElement();
  documentRef.activeElement = outside;
  return { documentRef, makeElement, makeDialog, outside };
}

test('nested modal stack owns focus in order and restores focus to the parent trigger', () => {
  const { documentRef, makeElement, makeDialog, outside } = dialogHarness();
  const parent = makeDialog();
  const unregisterParent = registerDialog(parent);
  const trigger = makeElement(parent);
  documentRef.activeElement = trigger;
  const child = makeDialog();
  const unregisterChild = registerDialog(child);

  assert.equal(isTopDialog(parent), false);
  assert.equal(isTopDialog(child), true);
  assert.equal(documentRef.body.style.overflow, 'hidden');
  assert.equal(documentRef.body.style.paddingRight, '20px');

  unregisterChild();
  assert.equal(isTopDialog(parent), true);
  assert.equal(documentRef.activeElement, trigger);
  assert.equal(documentRef.body.style.overflow, 'hidden');

  unregisterParent();
  assert.equal(documentRef.activeElement, outside);
  assert.equal(documentRef.body.style.overflow, 'auto');
  assert.equal(documentRef.body.style.paddingRight, '6px');
});

test('removing a background dialog does not unlock scrolling while a child remains open', () => {
  const { documentRef, makeElement, makeDialog } = dialogHarness();
  const parent = makeDialog();
  const unregisterParent = registerDialog(parent);
  const trigger = makeElement(parent);
  documentRef.activeElement = trigger;
  const child = makeDialog();
  const unregisterChild = registerDialog(child);

  unregisterParent();
  assert.equal(isTopDialog(child), true);
  assert.equal(documentRef.body.style.overflow, 'hidden');
  assert.equal(documentRef.activeElement, trigger);

  unregisterChild();
  assert.equal(documentRef.body.style.overflow, 'auto');
});

test('shared modal focus helper traps Tab and ignores dialogs behind the active child', async () => {
  const source = await read('../src/lib/dialogFocus.ts');
  assert.match(source, /event\.key === 'Escape'/);
  assert.match(source, /event\.key !== 'Tab'/);
  assert.match(source, /event\.shiftKey/);
  assert.match(source, /isTopDialog\(dialog\)/);
  assert.match(source, /registerDialog\(dialog\)/);
  assert.match(source, /document\.activeElement/);
});

test('critical dialogs expose semantics and use shared keyboard/focus management', async () => {
  const paths = [
    '../src/components/MessageReportDialog.tsx',
    '../src/components/UserProfileModal.tsx',
    '../src/components/AvatarEditor.tsx',
    '../src/components/GroupsPage.tsx',
    '../src/components/ProfilePage.tsx',
    '../src/components/MatchPage.tsx',
    '../src/components/ChatsPage.tsx',
  ];
  const sources = await Promise.all(paths.map(read));
  for (const source of sources) {
    assert.match(source, /useDialogFocus/);
    assert.match(source, /role="dialog"/);
    assert.match(source, /aria-modal="true"/);
    assert.match(source, /aria-labelledby=/);
  }
});

test('report dialogs expose helpful accessible descriptions', async () => {
  const [report, profile] = await Promise.all([
    read('../src/components/MessageReportDialog.tsx'),
    read('../src/components/UserProfileModal.tsx'),
  ]);
  assert.match(report, /aria-describedby="message-report-description"/);
  assert.match(profile, /aria-labelledby="iskra-profile-dialog-title"/);
});

test('signed-in home and reusable hero use first-party sport artwork only', async () => {
  const [home, hero] = await Promise.all([
    read('../src/components/HomePage.tsx'),
    read('../src/components/Hero.tsx'),
  ]);
  for (const source of [home, hero]) {
    assert.doesNotMatch(source, /images\.unsplash\.com|images\.pexels\.com/i);
    assert.match(source, /\/visuals\//);
  }
  for (const asset of [
    '../public/visuals/sport-court-hero.svg',
    '../public/visuals/volleyball.svg',
    '../public/visuals/basketball.svg',
    '../public/visuals/football.svg',
    '../public/visuals/gym.svg',
  ]) {
    const svg = await read(asset);
    assert.match(svg, /<svg[\s>]/);
    assert.doesNotMatch(svg, /<script|https?:\/\/(?!www\.w3\.org)/i);
  }
});

test('home distinguishes an empty community list from a failed request and offers retry', async () => {
  const source = await read('../src/components/HomePage.tsx');
  assert.match(source, /communitiesError/);
  assert.match(source, /Не удалось загрузить сообщества/);
  assert.match(source, /Повторить/);
  assert.match(source, /reloadKey/);
});

test('mobile navigation backdrop cannot cover desktop layout after resizing', async () => {
  const source = await read('../src/components/AppNav.tsx');
  assert.match(source, /fixed inset-0 z-\[39\] bg-transparent lg:hidden/);
});

test('modal focus trap excludes hidden and disabled controls from keyboard navigation', async () => {
  const source = await read('../src/lib/dialogFocus.ts');
  assert.match(source, /input:not\(\[disabled\]\):not\(\[type="hidden"\]\)/);
  assert.match(source, /element\.matches\(':disabled'\)/);
  assert.match(source, /element\.closest\('\[inert\], \[aria-hidden="true"\]'\)/);
  assert.match(source, /element\.getClientRects\(\)\.length > 0/);
  assert.match(source, /style\.visibility !== 'hidden'/);
});
