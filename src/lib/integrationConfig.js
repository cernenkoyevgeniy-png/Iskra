export const ISKRA_TEST_ALLOWED_HOST = 'exvtakhkwvfqhdsuajzk.supabase.co';

const REQUIRED_VARS = [
  'ISKRA_TEST_SUPABASE_URL',
  'ISKRA_TEST_SUPABASE_ANON_KEY',
  'ISKRA_TEST_USER_A_EMAIL',
  'ISKRA_TEST_USER_A_PASSWORD',
  'ISKRA_TEST_USER_B_EMAIL',
  'ISKRA_TEST_USER_B_PASSWORD',
];

/**
 * Read the opt-in staging configuration without ever returning secrets in errors.
 * Once the integration flag is enabled, missing or unsafe configuration is invalid
 * rather than silently converting the entire integration suite into skipped tests.
 */
export function getIntegrationConfig(env = {}) {
  const enabled = env.ISKRA_RUN_INTEGRATION_TESTS === 'true';
  if (!enabled) {
    return {
      enabled: false,
      valid: false,
      error: 'Integration tests are not enabled.',
    };
  }

  const missing = REQUIRED_VARS.filter((name) => {
    const value = env[name];
    return typeof value !== 'string' || value.trim().length === 0;
  });
  if (missing.length > 0) {
    return {
      enabled: true,
      valid: false,
      error: `Missing required integration variables: ${missing.join(', ')}`,
    };
  }

  let parsedUrl;
  try {
    parsedUrl = new URL(env.ISKRA_TEST_SUPABASE_URL);
  } catch {
    return {
      enabled: true,
      valid: false,
      error: 'ISKRA_TEST_SUPABASE_URL must be a valid HTTPS URL.',
    };
  }

  if (parsedUrl.protocol !== 'https:') {
    return {
      enabled: true,
      valid: false,
      error: 'ISKRA_TEST_SUPABASE_URL must use HTTPS.',
    };
  }

  if (parsedUrl.hostname !== ISKRA_TEST_ALLOWED_HOST) {
    return {
      enabled: true,
      valid: false,
      error: `Integration tests are restricted to ${ISKRA_TEST_ALLOWED_HOST}.`,
    };
  }

  if (env.ISKRA_TEST_USER_A_EMAIL.trim().toLowerCase() === env.ISKRA_TEST_USER_B_EMAIL.trim().toLowerCase()) {
    return {
      enabled: true,
      valid: false,
      error: 'Integration tests require two different disposable accounts.',
    };
  }

  return {
    enabled: true,
    valid: true,
    credentials: {
      url: parsedUrl.origin,
      anonKey: env.ISKRA_TEST_SUPABASE_ANON_KEY,
      emailA: env.ISKRA_TEST_USER_A_EMAIL.trim(),
      passwordA: env.ISKRA_TEST_USER_A_PASSWORD,
      emailB: env.ISKRA_TEST_USER_B_EMAIL.trim(),
      passwordB: env.ISKRA_TEST_USER_B_PASSWORD,
    },
  };
}
