import test from 'node:test';
import assert from 'node:assert/strict';
import {
  getAvatarCacheKey,
  shouldResetAvatarUrlCache,
} from '../src/lib/avatarCache.js';

test('rotates avatar cache when the authenticated account changes', () => {
  assert.equal(shouldResetAvatarUrlCache('TOKEN_REFRESHED', 'user-a', 'user-b'), true);
});

test('rotates avatar cache on same-account sign-in and recovery events', () => {
  assert.equal(shouldResetAvatarUrlCache('SIGNED_IN', 'user-a', 'user-a'), true);
  assert.equal(shouldResetAvatarUrlCache('PASSWORD_RECOVERY', 'user-a', 'user-a'), true);
  assert.equal(shouldResetAvatarUrlCache('USER_UPDATED', 'user-a', 'user-a'), true);
});

test('does not rotate cache for a routine token refresh by the same user', () => {
  assert.equal(shouldResetAvatarUrlCache('TOKEN_REFRESHED', 'user-a', 'user-a'), false);
  assert.equal(shouldResetAvatarUrlCache('INITIAL_SESSION', 'user-a', 'user-a'), false);
});

test('cache keys from different authentication generations never collide', () => {
  assert.notEqual(
    getAvatarCacheKey(1, 'user/avatar.jpg'),
    getAvatarCacheKey(2, 'user/avatar.jpg'),
  );
});
