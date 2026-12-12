export const MAX_MESSAGE_LENGTH = 4000;

export function normalizeMessageBody(value) {
  if (typeof value !== 'string') throw new TypeError('Сообщение должно быть текстом');
  const body = value.trim();
  if (!body) throw new Error('Пустое сообщение');
  // Match PostgreSQL char_length(): count Unicode code points, not UTF-16 code units.
  if (Array.from(body).length > MAX_MESSAGE_LENGTH) {
    throw new Error(`Сообщение не должно превышать ${MAX_MESSAGE_LENGTH} символов`);
  }
  return body;
}
