const CACHE_RESET_EVENTS = new Set([
  'SIGNED_IN',
  'SIGNED_OUT',
  'PASSWORD_RECOVERY',
  'USER_UPDATED',
]);

/**
 * A signed Storage URL is scoped to the current authentication context.
 * Account changes always rotate the cache; explicit sign-in/out and recovery
 * events also rotate it when the same account ID is reused.
 */
export function shouldResetAvatarUrlCache(event, previousUserId, nextUserId) {
  return previousUserId !== nextUserId || CACHE_RESET_EVENTS.has(event);
}

export function getAvatarCacheKey(generation, value) {
  return `${generation}:${value}`;
}
