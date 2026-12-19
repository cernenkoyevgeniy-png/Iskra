const PROFILE_AVATAR_PATH = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\/avatar\.jpg$/i;

const STORAGE_PATH_MARKERS = [
  "/storage/v1/object/public/avatars/",
  "/storage/v1/object/sign/avatars/",
  "/storage/v1/object/authenticated/avatars/",
];

/**
 * Extracts the single supported profile-avatar object path.
 * Accepts the new path form and legacy Supabase public URLs, but never returns
 * an arbitrary remote URL or a path outside the per-user avatar object.
 */
export function getAvatarStoragePath(value) {
  if (typeof value !== "string" || value.trim() === "") return null;

  const input = value.trim();
  let candidate = input;

  if (/^https?:\/\//i.test(input)) {
    let pathname;
    try {
      pathname = new URL(input).pathname;
    } catch {
      return null;
    }

    const marker = STORAGE_PATH_MARKERS.find((part) => pathname.includes(part));
    if (!marker) return null;
    candidate = pathname.slice(pathname.indexOf(marker) + marker.length);
  } else {
    candidate = candidate.split(/[?#]/, 1)[0];
  }

  try {
    candidate = decodeURIComponent(candidate);
  } catch {
    return null;
  }

  if (!PROFILE_AVATAR_PATH.test(candidate)) return null;
  return candidate;
}
