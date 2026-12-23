import test from 'node:test';
import assert from 'node:assert/strict';
import { getIntegrationConfig, ISKRA_TEST_ALLOWED_HOST } from '../src/lib/integrationConfig.js';

const validEnv = {
  ISKRA_RUN_INTEGRATION_TESTS: 'true',
  ISKRA_TEST_SUPABASE_URL: `https://${ISKRA_TEST_ALLOWED_HOST}`,
  ISKRA_TEST_SUPABASE_ANON_KEY: 'test-anon-key',
  ISKRA_TEST_USER_A_EMAIL: 'account-a@example.invalid',
  ISKRA_TEST_USER_A_PASSWORD: 'secret-a',
  ISKRA_TEST_USER_B_EMAIL: 'account-b@example.invalid',
  ISKRA_TEST_USER_B_PASSWORD: 'secret-b',
};

test('integration tests are disabled by default', () => {
  const config = getIntegrationConfig({});
  assert.equal(config.enabled, false);
  assert.equal(config.valid, false);
});

test('accepts two distinct disposable accounts on the isolated staging host', () => {
  const config = getIntegrationConfig(validEnv);
  assert.equal(config.enabled, true);
  assert.equal(config.valid, true);
  assert.equal(config.credentials.url, `https://${ISKRA_TEST_ALLOWED_HOST}`);
});

test('fails closed when opt-in is true but any required secret is missing', () => {
  const { ISKRA_TEST_USER_B_PASSWORD: _ignored, ...incomplete } = validEnv;
  const config = getIntegrationConfig(incomplete);
  assert.equal(config.enabled, true);
  assert.equal(config.valid, false);
  assert.match(config.error, /ISKRA_TEST_USER_B_PASSWORD/);
  assert.doesNotMatch(config.error, /secret-a|test-anon-key/);
});

test('rejects any Supabase host other than the isolated staging project', () => {
  const config = getIntegrationConfig({
    ...validEnv,
    ISKRA_TEST_SUPABASE_URL: 'https://other-project.supabase.co',
  });
  assert.equal(config.valid, false);
  assert.match(config.error, /restricted to/);
});

test('rejects non-HTTPS Supabase URLs', () => {
  const config = getIntegrationConfig({
    ...validEnv,
    ISKRA_TEST_SUPABASE_URL: `http://${ISKRA_TEST_ALLOWED_HOST}`,
  });
  assert.equal(config.valid, false);
  assert.match(config.error, /HTTPS/);
});

test('rejects the same email for both integration accounts', () => {
  const config = getIntegrationConfig({
    ...validEnv,
    ISKRA_TEST_USER_B_EMAIL: validEnv.ISKRA_TEST_USER_A_EMAIL,
  });
  assert.equal(config.valid, false);
  assert.match(config.error, /two different disposable accounts/);
});
