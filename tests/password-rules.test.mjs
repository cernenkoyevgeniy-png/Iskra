import test from 'node:test';
import assert from 'node:assert/strict';
import { getPasswordValidationError, MIN_PASSWORD_LENGTH } from '../src/lib/passwordRules.js';

test('accepts a password at the minimum length for signup', () => {
  assert.equal(getPasswordValidationError('a'.repeat(MIN_PASSWORD_LENGTH)), null);
});

test('rejects a password shorter than the minimum length', () => {
  assert.match(getPasswordValidationError('a'.repeat(MIN_PASSWORD_LENGTH - 1)), /не короче/);
});

test('accepts a matching password confirmation for recovery', () => {
  assert.equal(getPasswordValidationError('correct horse', 'correct horse'), null);
});

test('rejects a mismatched password confirmation for recovery', () => {
  assert.equal(getPasswordValidationError('correct horse', 'incorrect horse'), 'Пароли не совпадают');
});

test('rejects non-string password inputs', () => {
  assert.match(getPasswordValidationError(null), /должен быть текстом/);
});
