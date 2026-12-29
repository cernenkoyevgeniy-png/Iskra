export function shouldResetAvatarUrlCache(
  event: string,
  previousUserId: string | null,
  nextUserId: string | null,
): boolean;

export function getAvatarCacheKey(generation: number, value: string): string;
