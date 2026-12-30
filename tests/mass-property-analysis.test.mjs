import test from 'node:test';
import assert from 'node:assert/strict';

import { MAX_MESSAGE_LENGTH, normalizeMessageBody } from '../src/lib/messageRules.js';
import { getAvatarStoragePath } from '../src/lib/avatarRules.js';
import { filterPublicEvents } from '../src/lib/eventSearch.js';
import { filterPublicMatches } from '../src/lib/matchSearch.js';
import { getAvatarCropGeometry } from '../src/lib/avatarCropGeometry.js';
import {
  normalizeSportsBackendError,
  SPORTS_BACKEND_NOT_READY_MESSAGE,
} from '../src/lib/sportsBackendError.js';
import {
  isAllowedLocalSupabaseTarget,
  isAllowedStagingSupabaseTarget,
} from './integration/staging-target.mjs';

// Fixed seed: every failure can be reproduced locally and in CI.
const SEED = 0x5eedc0de;
const CASES_PER_DOMAIN = 50_000;
const EXPECTED_CASES = CASES_PER_DOMAIN * 7;

function makeRandom(seed = SEED) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let value = state;
    value = Math.imul(value ^ (value >>> 15), value | 1);
    value ^= value + Math.imul(value ^ (value >>> 7), value | 61);
    return ((value ^ (value >>> 14)) >>> 0) / 0x1_0000_0000;
  };
}

const random = makeRandom();
const randomInt = (max) => Math.floor(random() * max);
const alphabet = Array.from('abcXYZ0123456789 АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЫЬЭЮЯёабвгдеёжзийклмнопрстуфхцчшщыьэюя😀🏐\t\n\u00a0\u0301ＥＶ');
function randomText(maxLength = 32) {
  const size = randomInt(maxLength + 1);
  let result = '';
  for (let i = 0; i < size; i += 1) result += alphabet[randomInt(alphabet.length)];
  return result;
}

function randomUuid() {
  const hex = () => randomInt(16).toString(16);
  const part = (size) => Array.from({ length: size }, hex).join('');
  return `${part(8)}-${part(4)}-4${part(3)}-a${part(3)}-${part(12)}`;
}

function assertNear(actual, expected) {
  const tolerance = 1e-8 * Math.max(1, Math.abs(expected));
  assert.ok(Number.isFinite(actual), 'geometry output must be finite');
  assert.ok(Math.abs(actual - expected) <= tolerance, `${actual} must be near ${expected}`);
}

test(`mass property audit: ${EXPECTED_CASES.toLocaleString('en-US')} deterministic scenarios across seven domains`, () => {
  let analyzed = 0;

  // 1. Message validation: trim/idempotence, empty-body rejection and Unicode code-point limits.
  for (let i = 0; i < CASES_PER_DOMAIN; i += 1) {
    const value = randomText(40);
    const expected = value.trim();
    if (!expected) {
      assert.throws(() => normalizeMessageBody(value), /Пустое сообщение/);
    } else {
      const actual = normalizeMessageBody(value);
      assert.equal(actual, expected);
      assert.equal(normalizeMessageBody(actual), actual);
      assert.equal(Array.from(actual).length <= MAX_MESSAGE_LENGTH, true);
    }
    analyzed += 1;
  }
  // Boundary-focused Unicode samples near PostgreSQL's 4,000-code-point limit.
  for (let i = 0; i < 1_000; i += 1) {
    const count = MAX_MESSAGE_LENGTH - 5 + (i % 11);
    const value = '😀'.repeat(count);
    if (count <= MAX_MESSAGE_LENGTH) {
      assert.equal(Array.from(normalizeMessageBody(value)).length, count);
    } else {
      assert.throws(() => normalizeMessageBody(value), /4000 символов/);
    }
  }

  // 2. Avatar paths: canonical path, legacy signed URL, and traversal/extension rejection.
  for (let i = 0; i < CASES_PER_DOMAIN; i += 1) {
    const id = randomUuid();
    const canonical = `${id}/avatar.jpg`;
    assert.equal(getAvatarStoragePath(canonical), canonical);
    assert.equal(
      getAvatarStoragePath(`https://${id.slice(0, 12)}.supabase.co/storage/v1/object/sign/avatars/${canonical}?token=opaque`),
      canonical,
    );
    assert.equal(getAvatarStoragePath(`${id}/../avatar.jpg`), null);
    assert.equal(getAvatarStoragePath(`${id}/avatar.png`), null);
    assert.equal(getAvatarStoragePath(`${id}/nested/avatar.jpg`), null);
    analyzed += 1;
  }

  // 3. Event search: NFKC, case folding, ё/е equivalence, and negative matches.
  for (let i = 0; i < CASES_PER_DOMAIN; i += 1) {
    const suffix = randomText(18);
    const marker = i % 2 === 0 ? 'ЁЛКА' : 'ＥＶＥＮＴ';
    const query = i % 2 === 0 ? 'елка' : 'event';
    const event = {
      id: String(i),
      title: `${marker} ${suffix}`,
      description: randomText(20),
      sport_key: 'volleyball',
      organizer_name: randomText(12),
      venue_name: randomText(12),
      venue_area: randomText(12),
      city: randomText(12),
    };
    assert.deepEqual(filterPublicEvents([event], query), [event]);
    assert.deepEqual(filterPublicEvents([event], '§§NOT_PRESENT§§'), []);
    analyzed += 1;
  }

  // 4. Match search: same normalization guarantees and original object preservation.
  for (let i = 0; i < CASES_PER_DOMAIN; i += 1) {
    const suffix = randomText(18);
    const marker = i % 2 === 0 ? 'ЁЛКА' : 'ＥＶＥＮＴ';
    const query = i % 2 === 0 ? 'елка' : 'event';
    const match = {
      id: String(i),
      title: `${marker} ${suffix}`,
      description: randomText(20),
      sport_key: 'basketball',
      organizer_name: randomText(12),
      venue_name: randomText(12),
      venue_area: randomText(12),
      city: randomText(12),
    };
    assert.deepEqual(filterPublicMatches([match], query), [match]);
    assert.deepEqual(filterPublicMatches([match], '§§NOT_PRESENT§§'), []);
    analyzed += 1;
  }

  // 5. Avatar crop geometry: cover scaling, proportional output mapping, and finite results.
  for (let i = 0; i < CASES_PER_DOMAIN; i += 1) {
    const width = 1 + randomInt(12_000);
    const height = 1 + randomInt(12_000);
    const stage = 80 + randomInt(500);
    const output = 128 + randomInt(2_000);
    const zoom = 0.25 + random() * 2.75;
    const offset = {
      x: (random() * 2 - 1) * stage,
      y: (random() * 2 - 1) * stage,
    };
    const crop = getAvatarCropGeometry(width, height, zoom, offset, stage, output);
    const expectedScale = Math.max(stage / width, stage / height);
    const scale = output / stage;
    assertNear(Math.min(crop.displayWidth, crop.displayHeight), stage * zoom);
    assertNear(crop.outputWidth, crop.displayWidth * scale);
    assertNear(crop.outputHeight, crop.displayHeight * scale);
    assertNear(crop.outputX, (output - crop.outputWidth) / 2 + offset.x * scale);
    assertNear(crop.outputY, (output - crop.outputHeight) / 2 + offset.y * scale);
    assertNear(crop.displayWidth, width * expectedScale * zoom);
    analyzed += 1;
  }

  // 6. Backend error mapping: missing-backend signatures are generic; other failures remain distinct.
  const missingCodes = ['PGRST202', 'PGRST205', '42883', '42P01'];
  for (let i = 0; i < CASES_PER_DOMAIN; i += 1) {
    const secretDetail = `internal_schema_${randomUuid()}_${randomText(12)}`;
    const mode = i % 4;
    if (mode === 0) {
      const result = normalizeSportsBackendError({
        code: missingCodes[randomInt(missingCodes.length)],
        message: secretDetail,
      });
      assert.equal(result.message, SPORTS_BACKEND_NOT_READY_MESSAGE);
      assert.equal(result.message.includes(secretDetail), false);
    } else if (mode === 1) {
      assert.equal(
        normalizeSportsBackendError({ status: 404, message: secretDetail }).message,
        SPORTS_BACKEND_NOT_READY_MESSAGE,
      );
    } else if (mode === 2) {
      const original = new Error(secretDetail);
      assert.strictEqual(normalizeSportsBackendError(original), original);
    } else {
      assert.equal(
        normalizeSportsBackendError({ code: '42501', message: secretDetail }).message,
        secretDetail,
      );
    }
    analyzed += 1;
  }

  // 7. Target allow-lists: only the exact disposable staging project and loopback target pass.
  const requiredRef = 'gukdrvrqjcffgtyzaqpn';
  for (let i = 0; i < CASES_PER_DOMAIN; i += 1) {
    let wrongRef = randomUuid().replaceAll('-', '').slice(0, 20);
    if (wrongRef === requiredRef) wrongRef = 'x' + wrongRef.slice(1);
    assert.equal(
      isAllowedStagingSupabaseTarget(`https://${wrongRef}.supabase.co`, wrongRef),
      false,
    );
    assert.equal(
      isAllowedStagingSupabaseTarget(
        'https://gukdrvrqjcffgtyzaqpn.supabase.co',
        'gukdrvrqjcffgtyzaqpn',
      ),
      true,
    );
    assert.equal(isAllowedLocalSupabaseTarget('http://127.0.0.1:54321'), true);
    assert.equal(
      isAllowedLocalSupabaseTarget(`http://127.0.0.1:${54322 + (i % 1000)}`),
      false,
    );
    analyzed += 1;
  }

  assert.equal(analyzed, EXPECTED_CASES);
  console.log(`MASS_PROPERTY_ANALYSIS_PASS cases=${analyzed} seed=0x${SEED.toString(16)} domains=7`);
});
