import { normalizeMessageBody } from '@/lib/messageRules.js';
import { supabase } from '@/lib/supabase';
import type { DirectMessage } from '@/lib/types';

export async function fetchDirectMessages(
  otherUserId: string,
  before?: Pick<DirectMessage, 'id' | 'created_at'>,
): Promise<DirectMessage[]> {
  const me = (await supabase.auth.getUser()).data.user;
  if (!me) throw new Error('Не авторизован');

  const query = supabase
    .from('direct_messages')
    .select('*')
    .or(before
      ? `and(sender_id.eq.${me.id},recipient_id.eq.${otherUserId},or(created_at.lt.${before.created_at},and(created_at.eq.${before.created_at},id.lt.${before.id}))),and(sender_id.eq.${otherUserId},recipient_id.eq.${me.id},or(created_at.lt.${before.created_at},and(created_at.eq.${before.created_at},id.lt.${before.id})))`
      : `and(sender_id.eq.${me.id},recipient_id.eq.${otherUserId}),and(sender_id.eq.${otherUserId},recipient_id.eq.${me.id})`)
    .order('created_at', { ascending: false })
    .order('id', { ascending: false })
    .limit(50);

  const { data, error } = await query;
  if (error) throw error;
  return ((data ?? []) as DirectMessage[]).reverse();
}


export type MessageSearchScope = 'all' | 'direct' | 'group';

export type MessageSearchResult = {
  message_id: string;
  message_type: 'direct' | 'group';
  group_id: string | null;
  other_user_id: string | null;
  conversation_title: string;
  sender_id: string;
  sender_nickname: string;
  body_preview: string;
  created_at: string;
  has_more: boolean;
};

export async function searchMyMessages(
  query: string,
  scope: MessageSearchScope = 'all',
  limit = 20,
  before?: Pick<MessageSearchResult, 'message_id' | 'created_at'>,
): Promise<MessageSearchResult[]> {
  const { data, error } = await supabase.rpc('search_my_messages', {
    p_query: query.trim(),
    p_scope: scope,
    p_limit: limit,
    p_before_created_at: before?.created_at ?? null,
    p_before_message_id: before?.message_id ?? null,
  });
  if (error) throw error;
  return (data ?? []) as MessageSearchResult[];
}

export type DirectMessageWindow = {
  messages: DirectMessage[];
  hasOlder: boolean;
  hasNewer: boolean;
};

function directConversationFilter(
  meId: string,
  otherUserId: string,
  boundary?: Pick<DirectMessage, 'id' | 'created_at'>,
  direction: 'before' | 'after' = 'before',
): string {
  const cursor = boundary
    ? `,or(created_at.${direction === 'before' ? 'lt' : 'gt'}.${boundary.created_at},and(created_at.eq.${boundary.created_at},id.${direction === 'before' ? 'lt' : 'gt'}.${boundary.id}))`
    : '';
  return `and(sender_id.eq.${meId},recipient_id.eq.${otherUserId}${cursor}),and(sender_id.eq.${otherUserId},recipient_id.eq.${meId}${cursor})`;
}

export async function fetchDirectMessagesAfter(
  otherUserId: string,
  after: Pick<DirectMessage, 'id' | 'created_at'>,
  limit = 50,
): Promise<DirectMessage[]> {
  const me = (await supabase.auth.getUser()).data.user;
  if (!me) throw new Error('Не авторизован');

  const { data, error } = await supabase
    .from('direct_messages')
    .select('*')
    .or(directConversationFilter(me.id, otherUserId, after, 'after'))
    .order('created_at', { ascending: true })
    .order('id', { ascending: true })
    .limit(limit);

  if (error) throw error;
  return (data ?? []) as DirectMessage[];
}

export async function fetchDirectMessagesAround(
  otherUserId: string,
  targetMessageId: string,
  pageSize = 25,
): Promise<DirectMessageWindow> {
  const me = (await supabase.auth.getUser()).data.user;
  if (!me) throw new Error('Не авторизован');

  const conversation = directConversationFilter(me.id, otherUserId);
  const targetResult = await supabase
    .from('direct_messages')
    .select('*')
    .eq('id', targetMessageId)
    .or(conversation)
    .maybeSingle();

  if (targetResult.error) throw targetResult.error;
  if (!targetResult.data) {
    throw new Error('Сообщение больше недоступно или переписка изменилась.');
  }

  const target = targetResult.data as DirectMessage;
  const [olderResult, newerResult] = await Promise.all([
    supabase
      .from('direct_messages')
      .select('*')
      .or(directConversationFilter(me.id, otherUserId, target, 'before'))
      .order('created_at', { ascending: false })
      .order('id', { ascending: false })
      .limit(pageSize),
    supabase
      .from('direct_messages')
      .select('*')
      .or(directConversationFilter(me.id, otherUserId, target, 'after'))
      .order('created_at', { ascending: true })
      .order('id', { ascending: true })
      .limit(pageSize),
  ]);

  if (olderResult.error) throw olderResult.error;
  if (newerResult.error) throw newerResult.error;

  const older = (olderResult.data ?? []) as DirectMessage[];
  const newer = (newerResult.data ?? []) as DirectMessage[];
  return {
    messages: [...older.reverse(), target, ...newer],
    hasOlder: older.length === pageSize,
    hasNewer: newer.length === pageSize,
  };
}

export async function sendDirectMessage(
  recipientId: string,
  body: string,
  clientMessageId: string,
): Promise<DirectMessage> {
  const trimmed = normalizeMessageBody(body);
  const me = (await supabase.auth.getUser()).data.user;
  if (!me) throw new Error('Не авторизован');
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(clientMessageId)) {
    throw new Error('Не удалось подготовить сообщение. Обнови чат и попробуй снова.');
  }

  const { data, error } = await supabase
    .from('direct_messages')
    .insert({
      sender_id: me.id,
      recipient_id: recipientId,
      body: trimmed,
      client_message_id: clientMessageId,
    })
    .select('*')
    .maybeSingle();

  if (!error && data) return data as DirectMessage;

  // A request can time out after Postgres has committed the INSERT. Reconcile
  // with the same idempotency key before asking the user to retry.
  const { data: existing, error: lookupError } = await supabase
    .from('direct_messages')
    .select('*')
    .eq('sender_id', me.id)
    .eq('client_message_id', clientMessageId)
    .maybeSingle();

  if (lookupError) {
    if (error) throw error;
    throw lookupError;
  }

  if (existing) {
    // A key must never be reused for a different recipient or message body.
    if (existing.recipient_id !== recipientId || existing.body !== trimmed) {
      throw new Error('Идентификатор отправки уже связан с другим сообщением.');
    }
    return existing as DirectMessage;
  }

  if (error) throw error;
  throw new Error('Не удалось подтвердить отправку сообщения. Повтори попытку.');
}

export async function markDirectMessageRead(messageId: string) {
  const { error } = await supabase
    .from('direct_messages')
    .update({ read_at: new Date().toISOString() })
    .eq('id', messageId)
    .is('read_at', null);
  if (error) throw error;
}

export async function markConversationRead(otherUserId: string) {
  const { error } = await supabase
    .from('direct_messages')
    .update({ read_at: new Date().toISOString() })
    .eq('sender_id', otherUserId)
    .eq('recipient_id', (await supabase.auth.getUser()).data.user?.id)
    .is('read_at', null);
  if (error) throw error;
}

/**
 * Soft-delete своего сообщения: обнуляет тело и ставит deleted_at.
 * Строка остаётся, чтобы оба участника видели «Сообщение удалено».
 * RLS разрешает UPDATE только отправителю (для soft-delete) и получателю (для read_at).
 */
export async function deleteDirectMessage(messageId: string): Promise<void> {
  const { error } = await supabase
    .from('direct_messages')
    .update({ body: '', deleted_at: new Date().toISOString() })
    .eq('id', messageId);
  if (error) throw error;
}

export type ConversationRow = {
  other_user_id: string;
  other_nickname: string;
  other_avatar: string | null;
  last_body: string;
  last_at: string;
  unread: number;
};

export async function fetchConversations(): Promise<ConversationRow[]> {
  const { data, error } = await supabase.rpc('list_conversations');
  if (error) throw error;
  return (data ?? []) as ConversationRow[];
}

export async function getUnreadTotal(): Promise<number> {
  const me = (await supabase.auth.getUser()).data.user;
  if (!me) return 0;
  const { count, error } = await supabase
    .from('direct_messages')
    .select('id', { count: 'exact', head: true })
    .eq('recipient_id', me.id)
    .is('read_at', null)
    .is('deleted_at', null);
  // A failed count is not the same as an empty inbox. Preserve the last
  // known badge value in the caller and surface the query failure for logs.
  if (error) throw error;
  return count ?? 0;
}


export type ChatMessageType = 'direct' | 'group';
export type ChatMessageReportReason =
  | 'spam'
  | 'harassment'
  | 'personal_data'
  | 'threat'
  | 'inappropriate'
  | 'other';

export async function reportChatMessage(
  messageType: ChatMessageType,
  messageId: string,
  reason: ChatMessageReportReason,
  details?: string,
): Promise<void> {
  const { error } = await supabase.rpc('create_message_report', {
    p_message_type: messageType,
    p_message_id: messageId,
    p_reason: reason,
    p_details: details?.trim() || null,
  });
  if (error) throw error;
}
