import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const app = await readFile(new URL('../src/App.tsx', import.meta.url), 'utf8');

test('signed-in screens are lazy-loaded behind an accessible Suspense boundary', () => {
  for (const screen of [
    'HomePage', 'MatchPage', 'MatchesPage', 'PeoplePage', 'ChatsPage',
    'GroupsPage', 'EventsPage', 'ProfilePage', 'ModerationPage',
  ]) {
    assert.match(app, new RegExp(`const ${screen} = lazy\\(\\(\\) => import\\('`));
  }
  assert.match(app, /<Suspense fallback=/);
  assert.match(app, /aria-live="polite"/);
  assert.doesNotMatch(app, /import (HomePage|MatchPage|MatchesPage|PeoplePage|ChatsPage|GroupsPage|EventsPage|ProfilePage|ModerationPage) from/);
});
