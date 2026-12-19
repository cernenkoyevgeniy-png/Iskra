import test from 'node:test';
import assert from 'node:assert/strict';
import { getAvatarStoragePath } from '../src/lib/avatarRules.js';

const USER_ID = '123e4567-e89b-42d3-a456-426614174000';
const PATH = `${USER_ID}/avatar.jpg`;

test('accepts the canonical per-user avatar object path', () => {
  assert.equal(getAvatarStoragePath(PATH), PATH);
});

test('accepts an old Supabase public URL and strips its cache-buster', () => {
  const url = `https://example.supabase.co/storage/v1/object/public/avatars/${PATH}?v=1760000000000`;
  assert.equal(getAvatarStoragePath(url), PATH);
});

test('accepts a legacy signed or authenticated Supabase object URL', () => {
  const signed = `https://example.supabase.co/storage/v1/object/sign/avatars/${PATH}?token=opaque`;
  const authenticated = `https://example.supabase.co/storage/v1/object/authenticated/avatars/${PATH}`;
  assert.equal(getAvatarStoragePath(signed), PATH);
  assert.equal(getAvatarStoragePath(authenticated), PATH);
});

test('rejects arbitrary external image URLs', () => {
  assert.equal(getAvatarStoragePath('https://tracker.example/pixel.png'), null);
});

test('rejects traversal, extra path segments and non-JPEG object names', () => {
  assert.equal(getAvatarStoragePath(`${USER_ID}/../other/avatar.jpg`), null);
  assert.equal(getAvatarStoragePath(`${USER_ID}/nested/avatar.jpg`), null);
  assert.equal(getAvatarStoragePath(`${USER_ID}/avatar.png`), null);
});

test('rejects malformed or non-string values', () => {
  assert.equal(getAvatarStoragePath(''), null);
  assert.equal(getAvatarStoragePath('not-a-user/avatar.jpg'), null);
  assert.equal(getAvatarStoragePath(null), null);
  assert.equal(getAvatarStoragePath(123), null);
});
