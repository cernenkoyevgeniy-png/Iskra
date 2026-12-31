import { useCallback, useEffect, useRef, useState } from 'react';
import {
  Activity, Bell, CalendarDays, CheckCheck, ChevronRight, Flag, Handshake,
  Loader2, MessageCircle, RefreshCw, ShieldCheck, Users,
} from 'lucide-react';
import { safeErrorMessage } from '@/lib/safeErrorMessage';
import {
  listMyActivityNotifications,
  markAllMyActivityNotificationsRead,
  markMyActivityNotificationRead,
  type ActivityCategory,
  type ActivityFilter,
  type ActivityNotification,
} from '@/lib/activity';
import type { Tab } from '@/components/AppNav';

type Props = {
  onNavigate: (tab: Tab) => void;
  onOpenChat: (userId: string) => void;
  onOpenGroup: (groupId: string) => void;
  onUnreadCountChange: () => void | Promise<void>;
  unreadTotal: number | null;
};

const filters: Array<{ value: ActivityFilter; label: string }> = [
  { value: 'all', label: 'Всё' },
  { value: 'messages', label: 'Сообщения' },
  { value: 'communities', label: 'Сообщества' },
  { value: 'matches', label: 'Матчи' },
  { value: 'events', label: 'События' },
  { value: 'reports', label: 'Жалобы' },
];

const categoryLabel: Record<ActivityCategory, string> = {
  messages: 'Сообщение',
  communities: 'Сообщество',
  matches: 'Партнёр и матчи',
  events: 'Событие',
  reports: 'Безопасность',
};

function iconFor(category: ActivityCategory) {
  switch (category) {
    case 'messages': return MessageCircle;
    case 'communities': return Users;
    case 'matches': return Handshake;
    case 'events': return CalendarDays;
    case 'reports': return Flag;
  }
}

function formatDate(value: string): string {
  const date = new Date(value);
  if (!Number.isFinite(date.getTime())) return 'Недавно';
  return new Intl.DateTimeFormat('ru-RU', {
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  }).format(date);
}

export default function ActivityPage({ onNavigate, onOpenChat, onOpenGroup, onUnreadCountChange, unreadTotal }: Props) {
  const [filter, setFilter] = useState<ActivityFilter>('all');
  const [items, setItems] = useState<ActivityNotification[]>([]);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [markingAll, setMarkingAll] = useState(false);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const requestIdRef = useRef(0);

  const refresh = useCallback(async (quiet = false) => {
    const requestId = ++requestIdRef.current;
    if (quiet) setRefreshing(true);
    else setLoading(true);
    setError(null);
    try {
      const result = await listMyActivityNotifications(filter, 60);
      if (requestId === requestIdRef.current) setItems(result);
    } catch (cause) {
      if (requestId === requestIdRef.current) {
        setError(safeErrorMessage(cause, 'Не удалось загрузить центр активности.'));
      }
    } finally {
      if (requestId === requestIdRef.current) {
        setLoading(false);
        setRefreshing(false);
      }
    }
  }, [filter]);

  useEffect(() => {
    void refresh();
    const timer = window.setInterval(() => {
      if (document.visibilityState !== 'hidden') void refresh(true);
    }, 30000);
    return () => {
      requestIdRef.current += 1;
      window.clearInterval(timer);
    };
  }, [refresh]);

  const unreadCount = items.filter((item) => item.read_at === null).length;
  const globalUnreadCount = unreadTotal ?? unreadCount;

  const openItem = async (item: ActivityNotification) => {
    if (busyId) return;
    setError(null);
    setNotice(null);
    setBusyId(item.notification_id);
    try {
      if (item.read_at === null) {
        await markMyActivityNotificationRead(item.notification_id, item.kind);
        setItems((current) => current.map((row) => row.notification_id === item.notification_id
          ? { ...row, read_at: new Date().toISOString() }
          : row));
        await onUnreadCountChange();
      }
    } catch (cause) {
      setError(safeErrorMessage(cause, 'Не удалось отметить уведомление прочитанным.'));
      setBusyId(null);
      return;
    }

    setBusyId(null);
    if (item.kind === 'message_conversation') {
      if (item.actor_id) onOpenChat(item.actor_id);
      else setError('Не удалось определить собеседника для этого диалога.');
      return;
    }

    if (item.kind === 'group_message_conversation') {
      if (item.entity_id) onOpenGroup(item.entity_id);
      else setError('Не удалось определить сообщество для этого диалога.');
      return;
    }

    if (item.kind === 'mutual_sports_match') {
      if (item.actor_id) onOpenChat(item.actor_id);
      else setError('Не удалось открыть диалог с участником совпадения.');
      return;
    }

    const destination: Record<ActivityCategory, Tab> = {
      messages: 'chats',
      communities: 'communities',
      matches: 'matches',
      events: 'events',
      reports: 'profile',
    };
    onNavigate(destination[item.category]);
  };

  const markAllRead = async () => {
    if (markingAll || globalUnreadCount === 0) return;
    setMarkingAll(true);
    setError(null);
    setNotice(null);
    try {
      await markAllMyActivityNotificationsRead();
      const now = new Date().toISOString();
      setItems((current) => current.map((item) => ({ ...item, read_at: item.read_at ?? now })));
      await onUnreadCountChange();
      setNotice('Все уведомления отмечены прочитанными.');
    } catch (cause) {
      setError(safeErrorMessage(cause, 'Не удалось отметить уведомления прочитанными.'));
    } finally {
      setMarkingAll(false);
    }
  };

  return (
    <section className="iskra-page mx-auto max-w-5xl px-4 py-7 sm:px-6 sm:py-9">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <Bell className="h-6 w-6 text-spark-400" />
            <h1 className="font-display text-2xl font-extrabold tracking-tight sm:text-3xl">Центр активности</h1>
          </div>
          <p className="mt-2 max-w-2xl text-sm leading-6 text-white/55">
            Личные и групповые чаты, приглашения, матчи, события и обновления по обращениям — в одном месте.
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => void refresh(true)}
            disabled={loading || refreshing}
            className="inline-flex items-center gap-2 rounded-full border border-white/15 px-4 py-2 text-sm text-white/75 hover:bg-white/5 disabled:opacity-40"
          >
            <RefreshCw className={`h-4 w-4 ${refreshing ? 'animate-spin' : ''}`} /> Обновить
          </button>
          <button
            type="button"
            onClick={() => void markAllRead()}
            disabled={markingAll || loading || globalUnreadCount === 0}
            className="inline-flex items-center gap-2 rounded-full bg-spark-500 px-4 py-2 text-sm font-bold text-white disabled:cursor-not-allowed disabled:opacity-40"
          >
            {markingAll ? <Loader2 className="h-4 w-4 animate-spin" /> : <CheckCheck className="h-4 w-4" />}
            Прочитать всё
          </button>
        </div>
      </header>

      <div className="mt-6 flex items-center justify-between gap-3">
        <div className="flex min-w-0 flex-1 gap-2 overflow-x-auto pb-2" aria-label="Фильтр активности">
          {filters.map((item) => (
            <button
              key={item.value}
              type="button"
              aria-pressed={filter === item.value}
              onClick={() => setFilter(item.value)}
              className={`shrink-0 rounded-full border px-4 py-2 text-xs font-semibold transition ${filter === item.value
                ? 'border-spark-400 bg-spark-500/15 text-white'
                : 'border-white/10 text-white/55 hover:bg-white/5'}`}
            >
              {item.label}
            </button>
          ))}
        </div>
        <span className="shrink-0 text-xs tabular-nums text-white/40">{unreadTotal === null ? '—' : globalUnreadCount} новых</span>
      </div>

      {notice && (
        <p role="status" className="mt-3 flex items-center gap-2 rounded-xl border border-emerald-500/25 bg-emerald-500/10 p-3 text-sm text-emerald-200">
          <ShieldCheck className="h-4 w-4 shrink-0" /> {notice}
        </p>
      )}
      {error && (
        <p role="alert" className="mt-3 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200">{error}</p>
      )}

      <div className="mt-4 space-y-2">
        {loading ? (
          [0, 1, 2].map((item) => <div key={item} className="h-24 animate-pulse rounded-2xl border border-white/10 bg-white/[0.03]" />)
        ) : items.length > 0 ? (
          items.map((item) => {
            const Icon = iconFor(item.category);
            const unread = item.read_at === null;
            return (
              <button
                key={`${item.kind}:${item.notification_id}`}
                type="button"
                onClick={() => void openItem(item)}
                disabled={busyId === item.notification_id}
                className={`flex w-full items-start gap-3 rounded-2xl border p-4 text-left transition hover:border-spark-500/30 hover:bg-white/[0.04] disabled:opacity-60 sm:gap-4 sm:p-5 ${unread
                  ? 'border-spark-500/25 bg-spark-500/[0.055]'
                  : 'border-white/10 bg-white/[0.02]'}`}
              >
                <span className="relative flex h-11 w-11 shrink-0 items-center justify-center rounded-xl border border-white/10 bg-white/[0.04]">
                  <Icon className="h-5 w-5 text-spark-300" />
                  {unread && <span className="absolute -right-1 -top-1 h-2.5 w-2.5 rounded-full bg-spark-400 ring-2 ring-ink-950" />}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="flex flex-wrap items-center gap-2">
                    <span className="font-semibold text-white">{item.title}</span>
                    {item.unread_count > 0 && (
                      <span className="rounded-full bg-spark-500/15 px-2 py-0.5 text-[10px] font-bold text-spark-200">
                        {item.unread_count} непрочитанных
                      </span>
                    )}
                    <span className="ml-auto text-[11px] text-white/35">{formatDate(item.created_at)}</span>
                  </span>
                  <span className="mt-1 block text-sm leading-5 text-white/55">{item.body}</span>
                  <span className="mt-2 inline-flex items-center gap-1 text-[10px] font-semibold uppercase tracking-wider text-white/35">
                    {categoryLabel[item.category]} <ChevronRight className="h-3 w-3" />
                  </span>
                </span>
                {busyId === item.notification_id && <Loader2 className="mt-1 h-4 w-4 shrink-0 animate-spin text-white/40" />}
              </button>
            );
          })
        ) : error ? (
          <div className="rounded-2xl border border-dashed border-white/15 p-8 text-center">
            <Activity className="mx-auto h-8 w-8 text-white/30" />
            <p className="mt-3 font-semibold text-white/75">Не удалось загрузить активность</p>
            <button type="button" onClick={() => void refresh()} className="mt-3 inline-flex items-center gap-2 text-sm font-semibold text-spark-300">
              <RefreshCw className="h-4 w-4" /> Повторить
            </button>
          </div>
        ) : (
          <div className="rounded-2xl border border-dashed border-white/15 p-9 text-center">
            <Bell className="mx-auto h-8 w-8 text-white/30" />
            <p className="mt-3 font-semibold text-white/75">Пока нет активности</p>
            <p className="mt-1 text-sm leading-6 text-white/40">
              Здесь появятся личные и групповые сообщения, приглашения, спортивные события и обновления по обращениям.
            </p>
          </div>
        )}
      </div>

      {!loading && items.length >= 60 && (
        <p className="mt-5 text-center text-xs text-white/35">Показаны последние 60 записей. Старые события остаются в соответствующих разделах.</p>
      )}
    </section>
  );
}
