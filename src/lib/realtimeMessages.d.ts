export function appendUniqueMessage<T extends { id: string }>(
  messages: T[],
  incoming: T,
): T[];
