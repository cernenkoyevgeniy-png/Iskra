import { supabase } from '@/lib/supabase';
import { normalizeSportsBackendError } from '@/lib/sportsBackendError.js';

export type ActivityCategory = 'messages' | 'communities' | 'matches' | 'events' | 'reports';
export type ActivityFilter = 'all' | ActivityCategory;

export type ActivityKind =
  | 'message_conversation'
  | 'group_message_conversation'
  | 'match_notification'
  | 'group_invitation_received'
  | 'group_invitation_accepted'
  | 'group_invitation_declined'
  | 'event_registration_created'
  | 'event_registration_cancelled'
  | 'event_submission_approved'
  | 'event_submission_rejected'
  | 'event_cancelled'
  | 'mutual_sports_match'
  | 'report_status_changed';

export type ActivityNotification = {
  notification_id: string;
  category: ActivityCategory;
  kind: ActivityKind;
  title: string;
  body: string;
  actor_id: string | null;
  entity_type: 'group' | 'event' | 'user' | 'report';
  entity_id: string | null;
  read_at: string | null;
  created_at: string;
  unread_count: number;
};

export async function listMyActivityNotifications(
  category: ActivityFilter = 'all',
  limit = 60,
): Promise<ActivityNotification[]> {
  const { data, error } = await supabase.rpc('list_my_activity_notifications', {
    p_limit: Math.min(Math.max(Math.trunc(limit) || 60, 1), 100),
    p_category: category === 'all' ? null : category,
  });
  if (error) throw normalizeSportsBackendError(error);
  if (!Array.isArray(data)) return [];
  return data as ActivityNotification[];
}

export async function countMyUnreadActivityNotifications(): Promise<number> {
  const { data, error } = await supabase.rpc('count_my_unread_activity_notifications');
  if (error) throw normalizeSportsBackendError(error);
  const count = Number(data);
  if (!Number.isSafeInteger(count) || count < 0) {
    throw new Error('Сервер вернул некорректное количество уведомлений.');
  }
  return count;
}

export async function markMyActivityNotificationRead(
  notificationId: string,
  kind: ActivityKind,
): Promise<void> {
  const { error } = await supabase.rpc('mark_my_activity_notification_read', {
    p_notification_id: notificationId,
    p_kind: kind,
  });
  if (error) throw normalizeSportsBackendError(error);
}

export async function markAllMyActivityNotificationsRead(): Promise<number> {
  const { data, error } = await supabase.rpc('mark_all_my_activity_notifications_read');
  if (error) throw normalizeSportsBackendError(error);
  const changed = Number(data);
  if (!Number.isSafeInteger(changed) || changed < 0) {
    throw new Error('Сервер вернул некорректное число обновлённых уведомлений.');
  }
  return changed;
}
