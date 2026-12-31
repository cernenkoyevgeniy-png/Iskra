export type ConversationSearchFields = {
  other_nickname: string;
  last_body: string;
  unread: number;
};

function normalizeSearchText(value: string): string {
  return value
    .normalize('NFKC')
    .toLocaleLowerCase('ru-RU')
    .replaceAll('ё', 'е');
}

export function filterConversations<T extends ConversationSearchFields>(
  conversations: readonly T[],
  query: string,
  unreadOnly = false,
): T[] {
  const terms = normalizeSearchText(query).trim().split(/\\s+/).filter(Boolean);

  return conversations.filter((conversation) => {
    if (unreadOnly && conversation.unread <= 0) return false;
    if (terms.length === 0) return true;

    const searchableText = normalizeSearchText(
      `${conversation.other_nickname} ${conversation.last_body}`,
    );
    return terms.every((term) => searchableText.includes(term));
  });
}
