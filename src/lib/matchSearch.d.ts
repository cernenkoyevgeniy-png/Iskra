import type { PublicMatch } from './matches';

export function filterPublicMatches(
  matches: PublicMatch[],
  query: string,
  sportLabels?: Record<string, string>,
): PublicMatch[];
