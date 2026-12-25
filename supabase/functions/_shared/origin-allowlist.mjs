/**
 * Parse explicit HTTP origins for the delete-account Edge Function.
 * HTTPS is required except for localhost development origins. Paths, credentials,
 * query strings, fragments, and wildcard hosts are deliberately rejected.
 *
 * @param {string} configuredOrigins
 * @param {string[]} defaultOrigins
 * @returns {Set<string>}
 */
export function parseAllowedOrigins(configuredOrigins = "", defaultOrigins = []) {
  const allowed = new Set();

  for (const candidate of [...defaultOrigins, ...configuredOrigins.split(",")]) {
    const value = candidate.trim();
    if (!value) continue;

    try {
      const parsed = new URL(value);
      const isSecureOrigin = parsed.protocol === "https:";
      const isLocalDevelopmentOrigin =
        parsed.protocol === "http:"
        && (parsed.hostname === "localhost" || parsed.hostname === "127.0.0.1");

      if ((isSecureOrigin || isLocalDevelopmentOrigin) && parsed.origin === value) {
        allowed.add(parsed.origin);
      }
    } catch {
      // Ignore malformed environment entries; they must never widen CORS.
    }
  }

  return allowed;
}

/**
 * A missing Origin is allowed for non-browser clients, but they must still
 * pass the Edge Function's Bearer-token and recent-session authentication.
 *
 * @param {string | null} origin
 * @param {Set<string>} allowedOrigins
 * @returns {boolean}
 */
export function isAllowedOrigin(origin, allowedOrigins) {
  if (origin === null) return true;

  try {
    const parsed = new URL(origin);
    return parsed.origin === origin && allowedOrigins.has(parsed.origin);
  } catch {
    return false;
  }
}
