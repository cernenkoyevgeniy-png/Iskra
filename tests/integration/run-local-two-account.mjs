import { randomBytes, randomUUID } from 'node:crypto';
import { spawn } from 'node:child_process';
import { isAllowedLocalSupabaseTarget } from './staging-target.mjs';

const apiUrl = process.env.API_URL ?? '';
const anonKey = process.env.ANON_KEY ?? '';
const serviceRoleKey = process.env.SERVICE_ROLE_KEY ?? '';

if (!isAllowedLocalSupabaseTarget(apiUrl)) {
  throw new Error('Refusing to create test users: API_URL is not the exact local loopback Supabase endpoint.');
}
if (!anonKey || !serviceRoleKey) {
  throw new Error('Local Supabase status did not provide ANON_KEY and SERVICE_ROLE_KEY.');
}

const baseUrl = new URL(apiUrl).origin;
const createdUserIds = [];

async function adminRequest(method, path, body) {
  const response = await fetch(new URL(path, baseUrl), {
    method,
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
      'Content-Type': 'application/json',
    },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(15000),
  });

  const payload = await response.json().catch(() => null);
  if (!response.ok) {
    throw new Error(`Local Supabase Auth admin request failed (${method} ${response.status}).`);
  }
  return payload;
}

async function createDisposableUser(label) {
  const idPart = randomUUID().replaceAll('-', '').slice(0, 12);
  const email = `iskra-ci-${label}-${idPart}@example.invalid`;
  const password = randomBytes(32).toString('base64url');
  const nickname = `ci_${label}_${idPart}`;

  const result = await adminRequest('POST', '/auth/v1/admin/users', {
    email,
    password,
    email_confirm: true,
    user_metadata: {
      nickname,
      accepted_community_rules_version: '1.0',
      accepted_personal_data_consent_version: '1.0',
      accepted_privacy_policy_version: '0.1',
    },
  });

  const userId = result?.user?.id ?? result?.id;
  if (typeof userId !== 'string' || !userId) {
    throw new Error('Local Supabase Auth did not return an ID for a disposable test user.');
  }

  createdUserIds.push(userId);
  return { email, password, userId };
}

async function deleteDisposableUsers() {
  const errors = [];
  for (const userId of [...createdUserIds].reverse()) {
    try {
      await adminRequest('DELETE', `/auth/v1/admin/users/${encodeURIComponent(userId)}`);
    } catch (error) {
      errors.push(error);
    }
  }
  if (errors.length) {
    throw new Error(`Failed to delete ${errors.length} disposable local test account(s).`);
  }
}

async function runTwoAccountTest(accountA, accountB) {
  const child = spawn(
    process.execPath,
    ['--test', 'tests/integration/supabase-two-account.test.mjs'],
    {
      stdio: 'inherit',
      env: {
        ...process.env,
        ISKRA_RUN_LOCAL_INTEGRATION_TESTS: 'true',
        ISKRA_RUN_INTEGRATION_TESTS: 'false',
        ISKRA_TEST_SUPABASE_URL: apiUrl,
        ISKRA_TEST_SUPABASE_ANON_KEY: anonKey,
        ISKRA_STAGING_SUPABASE_PROJECT_REF: '',
        ISKRA_TEST_USER_A_EMAIL: accountA.email,
        ISKRA_TEST_USER_A_PASSWORD: accountA.password,
        ISKRA_TEST_USER_B_EMAIL: accountB.email,
        ISKRA_TEST_USER_B_PASSWORD: accountB.password,
      },
    },
  );

  const result = await new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('exit', (code, signal) => resolve({ code, signal }));
  });

  if (result.signal) {
    throw new Error(`Two-account local integration test stopped by signal ${result.signal}.`);
  }
  if (result.code !== 0) {
    throw new Error(`Two-account local integration test failed with exit code ${result.code}.`);
  }
}

let testFailure = null;
try {
  const accountA = await createDisposableUser('a');
  const accountB = await createDisposableUser('b');
  if (accountA.userId === accountB.userId) {
    throw new Error('Disposable integration accounts must be different users.');
  }
  await runTwoAccountTest(accountA, accountB);
} catch (error) {
  testFailure = error;
} finally {
  try {
    await deleteDisposableUsers();
  } catch (cleanupError) {
    testFailure ??= cleanupError;
  }
}

if (testFailure) {
  throw testFailure;
}

process.stdout.write('PASS: isolated local two-account integration test; disposable accounts deleted.\n');
