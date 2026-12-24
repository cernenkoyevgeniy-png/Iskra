import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('../src/components/MatchesPage.tsx', import.meta.url),
  'utf8',
);

test('comment composer locks mutable controls while a request is in flight', () => {
  assert.match(source, /sendInFlight\.current/);
  assert.match(source, /disabled=\{sending\}[\s\S]{0,80}onChange=\{\(e\) => setDraft/);
  assert.match(source, /className="sr-only" disabled=\{sending\}/);
  assert.match(source, /disabled=\{sending\} onClick=\{\(\) => \{ setCommentImageBlob/);
});

test('match submission locks inputs and rejects duplicate submissions', () => {
  assert.match(source, /submissionInFlight\.current/);
  assert.match(source, /const fieldsDisabled = saving \|\| pendingSubmissionCompletion/);
  assert.match(source, /disabled=\{fieldsDisabled\} required minLength=\{5\}/);
  assert.match(source, /className="sr-only" disabled=\{fieldsDisabled\}/);
  assert.match(source, /disabled=\{fieldsDisabled\} checked=\{adultSupervisionConfirmed\}/);
  assert.match(source, /onClick=\{onCancel\} disabled=\{fieldsDisabled\}/);
});
