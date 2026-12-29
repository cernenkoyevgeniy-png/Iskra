import test from 'node:test';
import assert from 'node:assert/strict';
import {
  normalizeSportsBackendError,
  SPORTS_BACKEND_NOT_READY_MESSAGE,
} from '../src/lib/sportsBackendError.js';

test('missing RPCs produce a clear not-saved message', () => {
  const error = normalizeSportsBackendError({
    code: 'PGRST202',
    message: 'Could not find the function public.list_matches in the schema cache',
  });
  assert.equal(error.message, SPORTS_BACKEND_NOT_READY_MESSAGE);
});

test('missing event tables and functions produce the same safe state', () => {
  assert.equal(
    normalizeSportsBackendError({ code: '42P01', message: 'relation public.events does not exist' }).message,
    SPORTS_BACKEND_NOT_READY_MESSAGE,
  );
  assert.equal(
    normalizeSportsBackendError({ code: '42883', message: 'function public.join_event does not exist' }).message,
    SPORTS_BACKEND_NOT_READY_MESSAGE,
  );
});

test('missing private media storage is described as an unavailable backend', () => {
  assert.equal(
    normalizeSportsBackendError({ statusCode: '404', message: 'Bucket match-media not found' }).message,
    SPORTS_BACKEND_NOT_READY_MESSAGE,
  );
});

test('permission and moderation errors remain distinct from a missing backend', () => {
  const denied = new Error('Запись недоступна из-за настроек блокировки');
  assert.strictEqual(normalizeSportsBackendError(denied), denied);
});

test('unknown errors preserve their original message', () => {
  assert.equal(
    normalizeSportsBackendError({ code: '42501', message: 'permission denied for table events' }).message,
    'permission denied for table events',
  );
});


test('numeric HTTP status fields identify a missing sports backend', () => {
  for (const error of [
    { statusCode: 404, message: 'Not Found' },
    { status: 404, message: 'Not Found' },
    { statusCode: '404', message: 'Not Found' },
  ]) {
    assert.equal(
      normalizeSportsBackendError(error).message,
      SPORTS_BACKEND_NOT_READY_MESSAGE,
    );
  }
});
