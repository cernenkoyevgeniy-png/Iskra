import assert from 'node:assert/strict';
import { test } from 'node:test';
import { getEventConfirmationError } from '../src/lib/eventRules.js';

test('event proposal requires both venue and adult supervision confirmations', () => {
  assert.equal(getEventConfirmationError({ publicVenueConfirmed: true, adultSupervisionConfirmed: true }), null);
  assert.match(getEventConfirmationError({ publicVenueConfirmed: false, adultSupervisionConfirmed: true }) ?? '', /публичной площадки/);
  assert.match(getEventConfirmationError({ publicVenueConfirmed: true, adultSupervisionConfirmed: false }) ?? '', /ответственного взрослого/);
  assert.match(getEventConfirmationError({ publicVenueConfirmed: false, adultSupervisionConfirmed: false }) ?? '', /ответственного взрослого/);
});
