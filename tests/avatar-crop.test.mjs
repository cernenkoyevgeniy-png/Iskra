import test from 'node:test';
import assert from 'node:assert/strict';
import { AVATAR_CROP_STAGE, getAvatarCropGeometry } from '../src/lib/avatarCropGeometry.js';

function assertNear(actual, expected) {
  assert.ok(Math.abs(actual - expected) < 1e-8, `expected ${actual} to be near ${expected}`);
}

test('square images fill the preview and output using the same geometry', () => {
  const crop = getAvatarCropGeometry(512, 512);

  assert.equal(AVATAR_CROP_STAGE, 222);
  assertNear(crop.displayWidth, 222);
  assertNear(crop.displayHeight, 222);
  assertNear(crop.outputX, 0);
  assertNear(crop.outputY, 0);
  assertNear(crop.outputWidth, 512);
  assertNear(crop.outputHeight, 512);
});

test('portrait images use a cover crop without changing the displayed region', () => {
  const crop = getAvatarCropGeometry(400, 800);

  assertNear(crop.displayWidth, 222);
  assertNear(crop.displayHeight, 444);
  assertNear(crop.outputX, 0);
  assertNear(crop.outputY, -256);
  assertNear(crop.outputWidth, 512);
  assertNear(crop.outputHeight, 1024);
});

test('zoom and drag offsets map proportionally from preview to saved image', () => {
  const crop = getAvatarCropGeometry(400, 800, 1.5, { x: 20, y: -10 });

  assertNear(crop.displayWidth, 333);
  assertNear(crop.displayHeight, 666);
  assertNear(crop.outputX, -128 + 20 * 512 / 222);
  assertNear(crop.outputY, -512 - 10 * 512 / 222);
  assertNear(crop.outputWidth, 768);
  assertNear(crop.outputHeight, 1536);
});

test('rejects invalid dimensions and scale values', () => {
  assert.throws(() => getAvatarCropGeometry(0, 100), /Invalid avatar crop geometry/);
  assert.throws(() => getAvatarCropGeometry(100, 100, 0), /Invalid avatar crop geometry/);
  assert.throws(() => getAvatarCropGeometry(100, 100, 1, { x: Number.NaN, y: 0 }), /Invalid avatar crop geometry/);
});
