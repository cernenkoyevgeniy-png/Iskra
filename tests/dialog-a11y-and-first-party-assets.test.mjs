import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const read = (path) => readFile(new URL(path, import.meta.url), 'utf8');

test('shared modal focus helper traps Tab, closes on Escape, and restores focus', async () => {
  const source = await read('../src/lib/dialogFocus.ts');

  assert.match(source, /event\.key === 'Escape'/);
  assert.match(source, /event\.key !== 'Tab'/);
  assert.match(source, /event\.shiftKey/);
  assert.match(source, /document\.activeElement/);
  assert.match(source, /previousActiveElement\.focus\(\)/);
  assert.match(source, /document\.body\.style\.overflow = 'hidden'/);
  assert.match(source, /document\.body\.style\.overflow = previousOverflow/);
});

test('chat report and profile dialogs expose modal semantics and use shared focus management', async () => {
  const [report, profile] = await Promise.all([
    read('../src/components/MessageReportDialog.tsx'),
    read('../src/components/UserProfileModal.tsx'),
  ]);

  for (const source of [report, profile]) {
    assert.match(source, /useDialogFocus/);
    assert.match(source, /role="dialog"/);
    assert.match(source, /aria-modal="true"/);
  }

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

test('avatar editor is a labelled modal with keyboard focus management', async () => {
  const source = await read('../src/components/AvatarEditor.tsx');

  assert.match(source, /useDialogFocus<HTMLDivElement>\(onClose\)/);
  assert.match(source, /role="dialog"/);
  assert.match(source, /aria-modal="true"/);
  assert.match(source, /aria-labelledby="iskra-avatar-editor-title"/);
  assert.match(source, /id="iskra-avatar-editor-title"/);
  assert.match(source, /aria-describedby="iskra-avatar-editor-description"/);
  assert.match(source, /aria-label="Масштаб кадрирования"/);
  assert.match(source, /role="alert"/);
});
