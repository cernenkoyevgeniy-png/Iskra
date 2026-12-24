import { supabase } from '@/lib/supabase';
import { LAUNCH_CITY, type Profile } from '@/lib/types';

export async function searchProfiles(opts: {
  query?: string;
  interests?: string[];
  limit?: number;
  city?: string;
}): Promise<Profile[]> {
  const { query = '', interests = [], limit = 50, city = LAUNCH_CITY } = opts;
  const { data, error } = await supabase.rpc('search_profiles', {
    nick_query: query,
    interest_filter: interests.length ? interests : null,
    limit_count: limit,
    city_filter: city,
  });
  if (error) throw error;
  return (data ?? []) as Profile[];
}

export async function getProfile(id: string): Promise<Profile | null> {
  return getProfileVisible(id);
}

export async function updateProfile(
  id: string,
  patch: Partial<Pick<Profile, 'nickname' | 'avatar_url' | 'bio' | 'interests' | 'city' | 'hidden_from_search' | 'hidden_from_match' | 'school' | 'grade' | 'show_school' | 'dm_privacy'>>,
) {
  // Без .select(): RETURNING * запросил бы school/grade/show_school, на которые
  // у authenticated нет SELECT-привилегии — весь UPDATE упал бы с 42501,
  // и avatar_url не сохранялся бы. Обновлённый профиль грузится через RPC.
  const { error } = await supabase
    .from('profiles')
    .update({ ...patch, updated_at: new Date().toISOString() })
    .eq('id', id);
  if (error) throw error;
}

export async function blockUser(blockedId: string) {
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError;
  if (!user) throw new Error('Не авторизован');
  if (user.id === blockedId) throw new Error('Нельзя заблокировать собственный аккаунт');

  const { error } = await supabase
    .from('blocks')
    .insert({ blocker_id: user.id, blocked_id: blockedId });
  if (error) throw error;
}

export async function unblockUser(blockedId: string) {
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError;
  if (!user) throw new Error('Не авторизован');

  const { error } = await supabase
    .from('blocks')
    .delete()
    .eq('blocker_id', user.id)
    .eq('blocked_id', blockedId);
  if (error) throw error;
}

export type BlockedUserSummary = {
  id: string;
  nickname: string;
  avatar_url: string | null;
  created_at: string;
};

export type MyReportSummary = {
  id: string;
  reason: string;
  status: 'new' | 'open' | 'reviewing' | 'resolved' | 'dismissed';
  created_at: string;
};

export async function listMyReports(): Promise<MyReportSummary[]> {
  const { data, error } = await supabase
    .from('reports')
    .select('id, reason, status, created_at')
    .order('created_at', { ascending: false })
    .limit(50);
  if (error) throw error;
  return (data ?? []) as MyReportSummary[];
}

export async function listBlockedUsers(): Promise<BlockedUserSummary[]> {
  // The server returns only the caller's own block list and the minimum
  // display fields needed to identify each blocked account.
  const { data, error } = await supabase.rpc('list_my_blocked_users');
  if (error) throw error;
  return (data ?? []) as BlockedUserSummary[];
}

export async function isBlocked(userId: string): Promise<boolean> {
  const { data, error } = await supabase
    .from('blocks')
    .select('blocked_id')
    .eq('blocked_id', userId)
    .maybeSingle();
  if (error) throw error;
  return !!data;
}

/**
 * Permanently deletes the currently authenticated account.
 * Re-authenticates with the current password, then delegates privileged
 * Storage/Auth cleanup to the JWT-protected delete-account Edge Function.
 */
export async function deleteOwnAccount(password: string): Promise<void> {
  const { data: { user }, error: userError } = await supabase.auth.getUser();
  if (userError) throw userError;
  if (!user?.email) throw new Error('Не удалось определить email аккаунта');

  const { data: authData, error: reauthError } = await supabase.auth.signInWithPassword({
    email: user.email,
    password,
  });
  if (reauthError) throw new Error('Пароль неверный или повторный вход не удался');
  if (!authData.user || authData.user.id !== user.id || !authData.session) {
    throw new Error('Повторная авторизация не подтверждена');
  }

  const { data, error } = await supabase.functions.invoke('delete-account', {
    headers: {
      Authorization: `Bearer ${authData.session.access_token}`,
    },
  });
  if (error) throw new Error(error.message || 'Не удалось удалить аккаунт');
  if (data?.deleted !== true) throw new Error('Сервер не подтвердил удаление аккаунта');

  // The Auth user is already deleted. Clear this browser's JWT locally;
  // the server-side function has already removed all sessions via Auth deletion.
  // Auth deletion is already committed server-side. Local sign-out must not
  // turn a successful permanent deletion into a misleading UI failure.
  await supabase.auth.signOut({ scope: 'local' }).catch(() => undefined);
}

export async function reportUser(reportedId: string, reason: string) {
  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError;
  if (!user) throw new Error('Не авторизован');
  if (user.id === reportedId) throw new Error('Нельзя пожаловаться на собственный профиль');

  const { error } = await supabase
    .from('reports')
    .insert({ reporter_id: user.id, reported_id: reportedId, reason });
  if (error) throw error;
}

/**
 * Загружает файл аватара: нормализует формат (HEIC → JPEG через canvas),
 * обрезает в квадрат 512×512, грузит в storage bucket 'avatars' и возвращает
 * публичный URL с cache-busting. Проверяет тип и размер.
 */
export async function uploadAvatar(userId: string, file: File): Promise<string> {
  const { cropToSquareBlob, uploadAvatarBlob } = await import('@/lib/avatar');
  const blob = await cropToSquareBlob(file);
  return uploadAvatarBlob(userId, blob, 'jpg');
}

/**
 * Сначала удаляет ссылку на аватар из профиля, затем best-effort удаляет
 * приватный объект Storage. Сбой очистки не должен оставлять битую ссылку.
 * Возвращает false, если профиль очищен, но объект Storage остался.
 */
export async function removeAvatar(userId: string, currentUrl: string): Promise<boolean> {
  await updateProfile(userId, { avatar_url: null });
  const { removeAvatarFromStorage } = await import('@/lib/avatar');
  try {
    await removeAvatarFromStorage(currentUrl);
    return true;
  } catch (error) {
    console.error('Avatar reference cleared, but Storage cleanup failed', error);
    return false;
  }
}

export type RecommendedUser = {
  id: string;
  nickname: string;
  avatar_url: string | null;
  bio: string;
  interests: string[];
  city: string | null;
  school: string | null;
  grade: string | null;
  common_interests: number;
  recommended_reason: string[];
};

export async function listRecommended(limit = 20, city = LAUNCH_CITY): Promise<RecommendedUser[]> {
  const { data, error } = await supabase.rpc('list_recommended', { limit_count: limit, city_filter: city });
  if (error) throw error;
  return (data ?? []) as RecommendedUser[];
}

export async function getProfileVisible(targetId: string): Promise<Profile | null> {
  const { data, error } = await supabase.rpc('get_profile_visible', { target_id: targetId });
  if (error) throw error;
  return data as Profile | null;
}
