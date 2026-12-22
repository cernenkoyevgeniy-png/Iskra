import test from 'node:test';
import assert from 'node:assert/strict';
import { AVATAR_CROP_STAGE, getAvatarCropGeometry } from '../src/lib/avatarCropGeometry.js';

test('square images fill the preview and output using the same geometry', () => {
  const crop = getAvatarCropGeometry(512, 512);

  assert.equal(AVATAR_CROP_STAGE, 224);
  assert.equal(crop.displayWidth, 224);
  assert.equal(crop.displayHeight, 224);
  assert.equal(crop.outputX, 0);
  assert.equal(crop.outputY, 0);
  assert.equal(crop.outputWidth, 512);
  assert.equal(crop.outputHeight, 512);
});

test('portrait images use a cover crop without changing the displayed region', () => {
  const crop = getAvatarCropGeometry(400, 800);

  assert.equal(crop.displayWidth, 224);
  assert.equal(crop.displayHeight, 448);
  assert.equal(crop.outputX, 0);
  assert.equal(crop.outputY, -256);
  assert.equal(crop.outputWidth, 512);
  assert.equal(crop.outputHeight, 1024);
});

test('zoom and drag offsets map proportionally from preview to saved image', () => {
  const crop = getAvatarCropGeometry(400, 800, 1.5, { x: 20, y: -10 });

  assert.equal(crop.displayWidth, 336);
  assert.equal(crop.displayHeight, 672);
  assert.equal(crop.outputX, 45.71428571428572);
  assert.equal(crop.outputY, -420.57142857142856);
  assert.equal(crop.outputWidth, 768);
  assert.equal(crop.outputHeight, 1536);
});

test('rejects invalid dimensions and scale values', () => {
  assert.throws(() => getAvatarCropGeometry(0, 100), /Invalid avatar crop geometry/);
  assert.throws(() => getAvatarCropGeometry(100, 100, 0), /Invalid avatar crop geometry/);
  assert.throws(() => getAvatarCropGeometry(100, 100, 1, { x: Number.NaN, y: 0 }), /Invalid avatar crop geometry/);
});
