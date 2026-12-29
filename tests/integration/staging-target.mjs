export const CONNECTED_ISKRA_PROJECT_REF = 'exvtakhkwvfqhdsuajzk';
export const REQUIRED_STAGING_PROJECT_REF = 'gukdrvrqjcffgtyzaqpn';

const PROJECT_REF_PATTERN = /^[a-z0-9]{20}$/;

export function isAllowedStagingSupabaseTarget(urlValue, projectRef) {
  if (
    typeof projectRef !== 'string' ||
    !PROJECT_REF_PATTERN.test(projectRef) ||
    projectRef === CONNECTED_ISKRA_PROJECT_REF ||
    projectRef !== REQUIRED_STAGING_PROJECT_REF
  ) {
    return false;
  }

  let parsed;
  try {
    parsed = new URL(urlValue);
  } catch {
    return false;
  }

  return (
    parsed.protocol === 'https:' &&
    parsed.hostname === projectRef + '.supabase.co' &&
    parsed.port === '' &&
    parsed.username === '' &&
    parsed.password === '' &&
    parsed.pathname === '/' &&
    parsed.search === '' &&
    parsed.hash === ''
  );
}

/**
 * The local integration runner may only use the default loopback Supabase API.
 * A cloud project, custom host, alternate port or URL with extra components
 * must never be treated as a disposable local environment.
 */
export function isAllowedLocalSupabaseTarget(urlValue) {
  let parsed;
  try {
    parsed = new URL(urlValue);
  } catch {
    return false;
  }

  return (
    parsed.protocol === 'http:' &&
    (parsed.hostname === '127.0.0.1' || parsed.hostname === 'localhost') &&
    parsed.port === '54321' &&
    parsed.username === '' &&
    parsed.password === '' &&
    parsed.pathname === '/' &&
    parsed.search === '' &&
    parsed.hash === ''
  );
}
