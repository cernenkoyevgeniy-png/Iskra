import { normalizeMessageBody } from '@/lib/messageRules.js';
import { supabase } from '@/lib/supabase';
import { LAUNCH_CITY, type Group, type GroupMember, type GroupMessage } from '@/lib/types';

export async function listMyGroups(): Promise<(Group & { member_count: number })[]> {
  const { data, error } = await supabase.rpc('list_sport_communities');
  if (error) throw error;
  return (data ?? []) as (Group & { member_count: number })[];
}

export async function createGroup(name: string, description: string, isPublic: boolean, sportKey: string, city = LAUNCH_CITY): Promise<Group> {
  const { data, error } = await supabase.rpc('create_sport_community', {
    p_name: name.trim(),
    p_description: description.trim(),
    p_is_public: isPublic,
    p_sport_key: sportKey,
    p_city: city,
  });
  if (error) throw error;
  if (!data) throw new Error('Не удалось создать группу');
  return data as Group;
}

export async function getGroup(groupId: string): Promise<Group | null> {
  const { data, error } = await supabase
    .from('groups')
    .select('*')
    .eq('id', groupId)
    .maybeSingle();
  if (error) throw error;
  return data as Group | null;
}

export type PublicGroup = {
  id: string;
  name: string;
  description: string;
  avatar_url: string | null;
  created_by: string;
  created_at: string;
  member_count: number;
  is_member: boolean;
  city: string;
  sport_key: string;
};

export async function searchPublicGroups(query: string, limit = 20, city = LAUNCH_CITY, sportKey?: string): Promise<PublicGroup[]> {
  const { data, error } = await supabase.rpc('search_sport_communities', {
    p_query: query.trim(),
    p_limit: limit,
    p_city: city,
    p_sport_key: sportKey ?? null,
  });
  if (error) throw error;
  return (data ?? []) as PublicGroup[];
}

export async function joinGroup(groupId: string): Promise<void> {
  const { error } = await supabase.rpc('join_group', { p_group_id: groupId });
  if (error) throw error;
}

export async function listGroupMembers(groupId: string): Promise<(GroupMember & { nickname: string; avatar_url: string | null })[]> {
  const { data, error } = await supabase
    .from('group_members')
    .select('group_id, user_id, is_admin, joined_at, profiles!group_members_profile_id_fkey(nickname, avatar_url)')
    .eq('group_id', groupId)
    .order('joined_at', { ascending: true });
  if (error) throw error;
  return ((data ?? []) as unknown as {
    group_id: string;
    user_id: string;
    is_admin: boolean;
    joined_at: string;
    profiles: { nickname: string | null; avatar_url: string | null } | null;
  }[]).map((r) => {
    // Profile RLS can legitimately return null for hidden or blocked users.
    // Keep the membership row so it cannot make the whole group chat fail.
    const profile = r.profiles;
    return {
      group_id: r.group_id,
      user_id: r.user_id,
      is_admin: r.is_admin,
      joined_at: r.joined_at,
      nickname: profile?.nickname?.trim() || 'Участник',
      avatar_url: profile?.avatar_url ?? null,
    };
  });
}

export async function addGroupMember(groupId: string, userId: string): Promise<void> {
  const { error } = await supabase.rpc('create_group_invitation', {
    p_group_id: groupId,
    p_invitee_id: userId,
  });
  if (error) throw error;
}

export type GroupInvitation = {
  id: string;
  group_id: string;
  group_name: string;
  inviter_id: string;
  inviter_nickname: string;
  created_at: string;
};

export async function listMyInvitations(): Promise<GroupInvitation[]> {
  const { data, error } = await supabase.rpc('list_my_invitations');
  if (error) throw error;
  return (data ?? []) as GroupInvitation[];
}

export async function acceptInvitation(invitationId: string): Promise<void> {
  const { error } = await supabase.rpc('accept_group_invitation', { p_invitation_id: invitationId });
  if (error) throw error;
}

export async function declineInvitation(invitationId: string): Promise<void> {
  const { error } = await supabase.rpc('decline_group_invitation', { p_invitation_id: invitationId });
  if (error) throw error;
}

export async function removeGroupMember(groupId: string, userId: string): Promise<void> {
  const { data, error } = await supabase
    .from('group_members')
    .delete()
    .eq('group_id', groupId)
    .eq('user_id', userId)
    .select('user_id')
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    throw new Error('Участника уже нет в сообществе или его нельзя исключить.');
  }
}

export async function setGroupAdmin(groupId: string, userId: string, isAdmin: boolean): Promise<void> {
  const { data, error } = await supabase
    .from('group_members')
    .update({ is_admin: isAdmin })
    .eq('group_id', groupId)
    .eq('user_id', userId)
    .select('user_id')
    .maybeSingle();
  if (error) throw error;
  if (!data) {
    throw new Error('Права участника не изменены: возможно, состав сообщества уже изменился.');
  }
}

export async function leaveGroup(groupId: string): Promise<void> {
  const { error } = await supabase.rpc('leave_group', { p_group_id: groupId });
  if (error) throw error;
}

export async function fetchGroupMessages(
  groupId: string,
  before?: Pick<GroupMessage, 'id' | 'created_at'>,
): Promise<GroupMessage[]> {
  let query = supabase
    .from('group_messages')
    .select('*')
    .eq('group_id', groupId)
    .order('created_at', { ascending: false })
    .order('id', { ascending: false })
    .limit(50);
  if (before) {
    query = query.or(`created_at.lt.${before.created_at},and(created_at.eq.${before.created_at},id.lt.${before.id})`);
  }

  const { data, error } = await query;
  if (error) throw error;
  return ((data ?? []) as GroupMessage[]).reverse();
}


export type GroupMessageWindow = {
  messages: GroupMessage[];
  hasOlder: boolean;
  hasNewer: boolean;
};

export async function fetchGroupMessagesAfter(
  groupId: string,
  after: Pick<GroupMessage, 'id' | 'created_at'>,
  limit = 50,
): Promise<GroupMessage[]> {
  const { data, error } = await supabase
    .from('group_messages')
    .select('*')
    .eq('group_id', groupId)
    .or(`created_at.gt.${after.created_at},and(created_at.eq.${after.created_at},id.gt.${after.id})`)
    .order('created_at', { ascending: true })
    .order('id', { ascending: true })
    .limit(limit);

  if (error) throw error;
  return (data ?? []) as GroupMessage[];
}

export async function fetchGroupMessagesAround(
  groupId: string,
  targetMessageId: string,
  pageSize = 25,
): Promise<GroupMessageWindow> {
  const targetResult = await supabase
    .from('group_messages')
    .select('*')
    .eq('group_id', groupId)
    .eq('id', targetMessageId)
    .maybeSingle();

  if (targetResult.error) throw targetResult.error;
  if (!targetResult.data) {
    throw new Error('Сообщение больше недоступно или ты больше не состоишь в сообществе.');
  }

  const target = targetResult.data as GroupMessage;
  const [olderResult, newerResult] = await Promise.all([
    supabase
      .from('group_messages')
      .select('*')
      .eq('group_id', groupId)
      .or(`created_at.lt.${target.created_at},and(created_at.eq.${target.created_at},id.lt.${target.id})`)
      .order('created_at', { ascending: false })
      .order('id', { ascending: false })
      .limit(pageSize),
    supabase
      .from('group_messages')
      .select('*')
      .eq('group_id', groupId)
      .or(`created_at.gt.${target.created_at},and(created_at.eq.${target.created_at},id.gt.${target.id})`)
      .order('created_at', { ascending: true })
      .order('id', { ascending: true })
      .limit(pageSize),
  ]);

  if (olderResult.error) throw olderResult.error;
  if (newerResult.error) throw newerResult.error;

  const older = (olderResult.data ?? []) as GroupMessage[];
  const newer = (newerResult.data ?? []) as GroupMessage[];
  return {
    messages: [...older.reverse(), target, ...newer],
    hasOlder: older.length === pageSize,
    hasNewer: newer.length === pageSize,
  };
}

export async function markMyGroupMessagesRead(groupId: string): Promise<number> {
  const { data, error } = await supabase.rpc('mark_my_group_messages_read', {
    p_group_id: groupId,
  });
  if (error) throw error;

  const marked = Number(data);
  if (!Number.isSafeInteger(marked) || marked < 0) {
    throw new Error('Сервер вернул некорректное число отметок прочтения.');
  }
  return marked;
}

export async function sendGroupMessage(
  groupId: string,
  body: string,
  clientMessageId: string,
): Promise<GroupMessage> {
  const trimmed = normalizeMessageBody(body);
  const me = (await supabase.auth.getUser()).data.user;
  if (!me) throw new Error('Не авторизован');
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(clientMessageId)) {
    throw new Error('Не удалось подготовить сообщение. Обнови чат и попробуй снова.');
  }

  const { data, error } = await supabase
    .from('group_messages')
    .insert({
      group_id: groupId,
      sender_id: me.id,
      body: trimmed,
      client_message_id: clientMessageId,
    })
    .select('*')
    .maybeSingle();

  if (!error && data) return data as GroupMessage;

  // A client timeout can happen after the transaction commits. Look up the
  // same per-group key before the UI offers a retry.
  const { data: existing, error: lookupError } = await supabase
    .from('group_messages')
    .select('*')
    .eq('group_id', groupId)
    .eq('sender_id', me.id)
    .eq('client_message_id', clientMessageId)
    .maybeSingle();

  if (lookupError) {
    if (error) throw error;
    throw lookupError;
  }

  if (existing) {
    if (existing.body !== trimmed) {
      throw new Error('Идентификатор отправки уже связан с другим сообщением.');
    }
    return existing as GroupMessage;
  }

  if (error) throw error;
  throw new Error('Не удалось подтвердить отправку сообщения. Повтори попытку.');
}
