import type { PublicEvent } from './events';

export function filterPublicEvents(
  events: PublicEvent[],
  query: string,
  sportLabels?: Record<string, string>,
): PublicEvent[];
