export const PRODUCTION_SUPABASE_PROJECT_REF = 'exvtakhkwvfqhdsuajzk';

const PROJECT_REF_PATTERN = /^[a-z0-9]{20}$/;

export function isAllowedStagingSupabaseTarget(urlValue, projectRef) {
  if (
    typeof projectRef !== 'string' ||
    !PROJECT_REF_PATTERN.test(projectRef) ||
    projectRef === PRODUCTION_SUPABASE_PROJECT_REF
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
