/**
 * Append a realtime or just-sent message only when its database ID is new.
 * Message text is deliberately not used for deduplication: repeating a message
 * with the same body is a valid user action, not proof that the row is a duplicate.
 */
export function appendUniqueMessage(messages, incoming) {
  if (messages.some((message) => message.id === incoming.id)) return messages;
  return [...messages, incoming];
}
