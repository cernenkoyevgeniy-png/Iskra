import { supabase } from '@/lib/supabase';
import { LAUNCH_CITY } from '@/lib/types';
import { getEventConfirmationError } from '@/lib/eventRules.js';
import type { EventSubmissionInput, EventStatus } from '@/lib/events';
import { normalizeSportsBackendError } from '@/lib/sportsBackendError.js';

export type PublicMatch = {
  id: string;
  title: string;
  description: string;
  sport_key: string;
  starts_at: string;
  ends_at: string;
  organizer_name: string;
  venue_name: string;
  venue_area: string;
  capacity: number;
  registered_count: number;
  is_registered: boolean;
  city: string;
  comment_count: number;
  image_path: string | null;
};

export type MatchSubmission = {
  id: string;
  title: string;
  status: EventStatus;
  starts_at: string;
  ends_at: string;
  moderator_note: string | null;
  created_at: string;
  image_path: string | null;
};

export type MatchInterestVote = -1 | 1 | null;

export type MatchInterestSummary = {
  match_id: string;
  positive_count: number;
  negative_count: number;
  my_vote: -1 | 1 | null;
};

export type MatchCommentReportReason = 'spam' | 'harassment' | 'personal_data' | 'inappropriate' | 'other';
export type MatchReportReason = 'unsafe_location' | 'misleading' | 'personal_data' | 'spam' | 'inappropriate' | 'other';

export type MatchNotification = {
  notification_id: string;
  match_id: string | null;
  match_title: string;
  message: string;
  read_at: string | null;
  created_at: string;
};

export type MatchComment = {
  id: string;
  body: string;
  created_at: string;
  author_nickname: string;
  is_mine: boolean;
  image_path: string | null;
  image_status: 'pending' | 'approved' | 'rejected' | null;
};

export async function listMyRegisteredMatches(sportKey?: string): Promise<PublicMatch[]> {
  const { data, error } = await supabase.rpc('list_my_registered_matches', {
    p_city: LAUNCH_CITY,
    p_sport_key: sportKey || null,
    p_limit: 50,
  });
  if (error) throw normalizeSportsBackendError(error);
  return (data ?? []) as PublicMatch[];
}

export async function listMatches(sportKey?: string): Promise<PublicMatch[]> {
  const { data, error } = await supabase.rpc('list_matches', {
    p_city: LAUNCH_CITY,
    p_sport_key: sportKey || null,
    p_limit: 50,
  });
  if (error) throw normalizeSportsBackendError(error);
  return (data ?? []) as PublicMatch[];
}

export async function listMatchInterestVotes(matchIds: string[]): Promise<MatchInterestSummary[]> {
  if (matchIds.length === 0) return [];
  if (matchIds.length > 50) throw new Error('За один запрос можно загрузить не более 50 матчей.');

  const { data, error } = await supabase.rpc('list_match_interest_votes', {
    p_match_ids: Array.from(new Set(matchIds)),
  });
  if (error) throw normalizeSportsBackendError(error);
  return (data ?? []) as MatchInterestSummary[];
}

export async function setMatchInterestVote(
  matchId: string,
  vote: MatchInterestVote,
): Promise<MatchInterestSummary> {
  const { data, error } = await supabase.rpc('set_match_interest_vote', {
    p_match_id: matchId,
    p_vote: vote,
  });
  if (error) throw normalizeSportsBackendError(error);
  const row = Array.isArray(data) ? data[0] : null;
  if (!row || typeof row.match_id !== 'string') {
    throw new Error('Сервер не вернул результат голосования.');
  }
  return row as MatchInterestSummary;
}

export async function submitMatch(input: EventSubmissionInput): Promise<string> {
  const confirmationError = getEventConfirmationError(input);
  if (confirmationError) throw new Error(confirmationError);

  const { data, error } = await supabase.rpc('create_match_submission', {
    p_title: input.title.trim(),
    p_description: input.description.trim(),
    p_sport_key: input.sportKey,
    p_starts_at: input.startsAt,
    p_ends_at: input.endsAt,
    p_organizer_name: input.organizerName.trim(),
    p_venue_name: input.venueName.trim(),
    p_venue_area: input.venueArea.trim(),
    p_capacity: input.capacity,
    p_public_venue_confirmed: input.publicVenueConfirmed,
    p_adult_supervision_confirmed: input.adultSupervisionConfirmed,
  });
  if (error) throw normalizeSportsBackendError(error);
  if (typeof data !== 'string') throw new Error('Сервер не вернул идентификатор заявки на матч.');
  return data;
}

export async function listMyMatchSubmissions(): Promise<MatchSubmission[]> {
  const { data, error } = await supabase.rpc('list_my_match_submissions');
  if (error) throw normalizeSportsBackendError(error);
  return (data ?? []) as MatchSubmission[];
}

export async function cancelMyMatchSubmission(matchId: string): Promise<void> {
  const { error } = await supabase.rpc('cancel_my_match_submission', {
    p_match_id: matchId,
  });
  if (error) throw normalizeSportsBackendError(error);
}

export async function cancelMyPublishedMatch(matchId: string, reason: string): Promise<number> {
  const { data, error } = await supabase.rpc('cancel_my_published_match', {
    p_match_id: matchId,
    p_reason: reason.trim(),
  });
  if (error) throw normalizeSportsBackendError(error);
  const count = Number(data);
  if (!Number.isInteger(count) || count < 0) {
    throw new Error('Сервер не вернул число уведомлённых участников.');
  }
  return count;
}

export async function submitMatchReport(
  matchId: string,
  reason: MatchReportReason,
  details = '',
): Promise<string> {
  const { data, error } = await supabase.rpc('create_match_report', {
    p_match_id: matchId,
    p_reason: reason,
    p_details: details.trim() || null,
  });
  if (error) throw normalizeSportsBackendError(error);
  if (typeof data !== 'string') throw new Error('Сервер не вернул номер жалобы.');
  return data;
}

export async function listMyMatchNotifications(): Promise<MatchNotification[]> {
  const { data, error } = await supabase.rpc('list_my_match_notifications', { p_limit: 30 });
  if (error) throw normalizeSportsBackendError(error);
  return (data ?? []) as MatchNotification[];
}

export async function countMyUnreadMatchNotifications(): Promise<number> {
  const { data, error } = await supabase.rpc('count_my_unread_match_notifications');
  if (error) throw normalizeSportsBackendError(error);
  const count = Number(data);
  if (!Number.isSafeInteger(count) || count < 0) {
    throw new Error('Сервер вернул некорректное количество непрочитанных уведомлений.');
  }
  return count;
}

export async function markMyMatchNotificationRead(notificationId: string): Promise<void> {
  const { error } = await supabase.rpc('mark_my_match_notification_read', {
    p_notification_id: notificationId,
  });
  if (error) throw normalizeSportsBackendError(error);
}

export async function listMatchComments(
  matchId: string,
  before?: Pick<MatchComment, 'id' | 'created_at'>,
): Promise<MatchComment[]> {
  const { data, error } = await supabase.rpc('list_match_comments', {
    p_match_id: matchId,
    p_limit: 50,
    p_before_created_at: before?.created_at ?? null,
    p_before_id: before?.id ?? null,
  });
  if (error) throw normalizeSportsBackendError(error);
  // The RPC pages newest-first; the UI renders each page oldest-to-newest.
  return ((data ?? []) as MatchComment[]).reverse();
}

export async function addMatchComment(matchId: string, body: string, imagePath: string | null = null): Promise<string> {
  const { data, error } = await supabase.rpc('add_match_comment_with_image', {
    p_match_id: matchId,
    p_body: body.trim(),
    p_image_path: imagePath,
  });
  if (error) throw normalizeSportsBackendError(error);
  if (typeof data !== 'string') throw new Error('Сервер не вернул идентификатор комментария.');
  return data;
}

export async function reportMatchComment(
  commentId: string,
  reason: MatchCommentReportReason,
  details = '',
): Promise<void> {
  const { error } = await supabase.rpc('create_match_comment_report', {
    p_comment_id: commentId,
    p_reason: reason,
    p_details: details.trim() || null,
  });
  if (error) throw normalizeSportsBackendError(error);
}

export async function deleteMatchComment(commentId: string): Promise<void> {
  const { error } = await supabase.rpc('delete_match_comment', { p_comment_id: commentId });
  if (error) throw normalizeSportsBackendError(error);
}


export const MATCH_IMAGE_MAX_BYTES = 2 * 1024 * 1024;
const MATCH_IMAGE_SIGNED_TTL_SECONDS = 120;
const matchImageUrlCache = new Map<string, { url: string; expiresAt: number }>();
let matchImageCacheUserId: string | null = null;

supabase.auth.onAuthStateChange((_event, session) => {
  const nextUserId = session?.user.id ?? null;
  if (nextUserId !== matchImageCacheUserId) {
    matchImageUrlCache.clear();
    matchImageCacheUserId = nextUserId;
  }
});

export class MatchMediaCleanupError extends Error {
  readonly path: string;

  constructor(path: string) {
    super('Фото не удалось прикрепить, а временный файл не удалось удалить. Очистку можно повторить ниже.');
    this.name = 'MatchMediaCleanupError';
    this.path = path;
  }
}

function validateMatchImage(blob: Blob) {
  if (blob.type !== 'image/jpeg') {
    throw new Error('Для матчей поддерживается JPEG. Выбери фото JPG или JPEG.');
  }
  if (blob.size < 1 || blob.size > MATCH_IMAGE_MAX_BYTES) {
    throw new Error('Фото должно весить не больше 2 МБ.');
  }
}

function normalizeMatchUploadError(error: { message?: string }): Error {
  if (/row-level security|policy|permission denied/i.test(error.message ?? '')) {
    return new Error(
      'Сервер отклонил загрузку. Возможные причины: достигнут лимит 10 фото за 24 часа или 20 МБ на аккаунт, публикация закрыта оператором либо у аккаунта нет доступа к этому матчу.',
    );
  }
  return normalizeSportsBackendError(error);
}

export async function resolveMatchMediaUrl(
  path: string | null | undefined,
  options: { forceRefresh?: boolean } = {},
): Promise<string | null> {
  if (!path) return null;

  const { data: sessionData, error: sessionError } = await supabase.auth.getSession();
  const userId = sessionData.session?.user.id ?? null;
  if (sessionError || !userId) {
    matchImageUrlCache.clear();
    matchImageCacheUserId = null;
    return null;
  }

  if (userId !== matchImageCacheUserId) {
    matchImageUrlCache.clear();
    matchImageCacheUserId = userId;
  }

  const cacheKey = userId + ':' + path;
  if (options.forceRefresh) matchImageUrlCache.delete(cacheKey);
  const cached = matchImageUrlCache.get(cacheKey);
  if (cached && cached.expiresAt > Date.now() + 15_000) return cached.url;

  const { data, error } = await supabase.storage
    .from('match-media')
    .createSignedUrl(path, MATCH_IMAGE_SIGNED_TTL_SECONDS);
  if (error || !data?.signedUrl) return null;

  // A session switch while the Storage request was in flight must not put a
  // signed URL issued for the previous account into the new account's cache.
  const { data: currentSession } = await supabase.auth.getSession();
  if (currentSession.session?.user.id !== userId || matchImageCacheUserId !== userId) {
    return null;
  }

  matchImageUrlCache.set(cacheKey, {
    url: data.signedUrl,
    expiresAt: Date.now() + (MATCH_IMAGE_SIGNED_TTL_SECONDS - 15) * 1000,
  });
  return data.signedUrl;
}

export async function deleteMatchMediaObject(path: string): Promise<void> {
  const { error } = await supabase.storage.from('match-media').remove([path]);
  if (error) throw normalizeSportsBackendError(error);
  // The cache is intentionally cleared across user namespaces after any deletion.
  for (const key of matchImageUrlCache.keys()) {
    if (key.endsWith(':' + path)) matchImageUrlCache.delete(key);
  }
}

export async function listMyOrphanedMatchMedia(): Promise<string[]> {
  const { data, error } = await supabase.rpc('list_my_orphaned_match_media', {
    p_limit: 100,
  });
  if (error) throw normalizeSportsBackendError(error);
  return ((data ?? []) as Array<{ image_path: string }>).map((item) => item.image_path);
}

export async function uploadMatchCoverImage(
  userId: string,
  matchId: string,
  blob: Blob,
): Promise<string> {
  validateMatchImage(blob);
  const path = userId + '/' + matchId + '/cover/' + crypto.randomUUID() + '.jpg';
  const { error: uploadError } = await supabase.storage
    .from('match-media')
    .upload(path, blob, { contentType: 'image/jpeg', cacheControl: '0', upsert: false });
  if (uploadError) throw normalizeMatchUploadError(uploadError);

  try {
    const { error } = await supabase.rpc('attach_match_cover_image', {
      p_match_id: matchId,
      p_image_path: path,
    });
    if (error) throw normalizeSportsBackendError(error);
    return path;
  } catch (cause) {
    try {
      await deleteMatchMediaObject(path);
    } catch {
      throw new MatchMediaCleanupError(path);
    }
    throw normalizeSportsBackendError(cause);
  }
}

export async function uploadMatchCommentImage(
  userId: string,
  matchId: string,
  blob: Blob,
): Promise<string> {
  validateMatchImage(blob);
  const path = userId + '/' + matchId + '/comments/' + crypto.randomUUID() + '.jpg';
  const { error } = await supabase.storage
    .from('match-media')
    .upload(path, blob, { contentType: 'image/jpeg', cacheControl: '0', upsert: false });
  if (error) throw normalizeMatchUploadError(error);
  return path;
}
