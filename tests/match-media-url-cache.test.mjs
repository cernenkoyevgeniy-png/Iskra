import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('../src/lib/matches.ts', import.meta.url),
  'utf8',
);
const imageComponent = await readFile(
  new URL('../src/components/MatchMediaImage.tsx', import.meta.url),
  'utf8',
);

test('signed match-media URLs are isolated to the active user session', () => {
  assert.match(source, /let matchImageCacheUserId: string \| null = null/);
  assert.match(source, /supabase\.auth\.onAuthStateChange[\s\S]*?matchImageUrlCache\.clear\(\)/);
  assert.match(source, /const cacheKey = userId \+ ':' \+ path/);
  assert.match(source, /currentSession\.session\?\.user\.id !== userId/);
  assert.match(source, /matchImageCacheUserId !== userId/);
  assert.match(source, /MATCH_IMAGE_SIGNED_TTL_SECONDS = 120/);
});

test('failed or delayed photo loads can force-refresh a signed URL once', () => {
  assert.match(source, /options: \{ forceRefresh\?: boolean \} = \{\}/);
  assert.match(source, /if \(options\.forceRefresh\) matchImageUrlCache\.delete\(cacheKey\)/);
  assert.match(imageComponent, /request\.retried/);
  assert.match(imageComponent, /resolveMatchMediaUrl\(request\.path, \{ forceRefresh: true \}\)/);
  assert.match(imageComponent, /requestRef\.current !== request/);
  assert.match(imageComponent, /onError=\{refreshExpiredUrl\}/);
});

test('match-media deletion invalidates cached signed URLs across user namespaces', () => {
  const start = source.indexOf('export async function deleteMatchMediaObject');
  const end = source.indexOf('\n}', start) + 2;
  assert.ok(start >= 0 && end > start);
  assert.match(source.slice(start, end), /key\.endsWith\(':' \+ path\)/);
  assert.match(source.slice(start, end), /matchImageUrlCache\.delete\(key\)/);
});


test('rendered signed URLs are scoped to both the current path and auth user', () => {
  assert.match(imageComponent, /const \{ user \} = useAuth\(\)/);
  assert.match(imageComponent, /userId: string \| null/);
  assert.match(imageComponent, /imageState\.path === path && imageState\.userId === userId/);
  assert.match(imageComponent, /\}, \[path, userId\]\)/);
  assert.match(imageComponent, /Never render a signed URL obtained for a previous path or auth session/);
});
