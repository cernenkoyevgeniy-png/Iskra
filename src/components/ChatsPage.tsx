import { safeErrorMessage } from '@/lib/safeErrorMessage';
import { useDialogFocus } from '@/lib/dialogFocus';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useAuth } from '@/lib/authContext';
import {
  fetchConversations, fetchDirectMessages, fetchDirectMessagesAround, fetchDirectMessagesAfter,
  searchMyMessages, sendDirectMessage, markConversationRead, deleteDirectMessage,
  type ConversationRow, type MessageSearchResult, type MessageSearchScope,
} from '@/lib/messages';
import { getProfile } from '@/lib/profiles';
import type { DirectMessage, Profile } from '@/lib/types';
import { filterConversations } from '@/lib/conversationSearch';
import { supabase } from '@/lib/supabase';
import {
  Send, ArrowLeft, Loader2, AlertCircle, MessageCircle, Users, Trash2, Flag, Search, X,
} from 'lucide-react';
import SparkMark from './SparkMark';
import Avatar from './Avatar';
import MessageReportDialog from './MessageReportDialog';

type Props = {
  initialUserId: string | null;
  initialMessageId?: string | null;
  onClearInitial: () => void;
  onOpenGroups: () => void;
  onOpenGroup: (groupId: string, messageId: string) => void;
};

function mergeDirectMessage(current: DirectMessage[], incoming: DirectMessage): DirectMessage[] {
  const merged = new Map(current.map((message) => [message.id, message]));
  merged.set(incoming.id, incoming);
  return [...merged.values()].sort((a, b) =>
    a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
  );
}

export default function ChatsPage({
  initialUserId,
  initialMessageId = null,
  onClearInitial,
  onOpenGroups,
  onOpenGroup,
}: Props) {
  const { user } = useAuth();
  const [conversations, setConversations] = useState<ConversationRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [conversationsError, setConversationsError] = useState<string | null>(null);
  const [searchQuery, setSearchQuery] = useState('');
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [messageSearchQuery, setMessageSearchQuery] = useState('');
  const [messageSearchScope, setMessageSearchScope] = useState<MessageSearchScope>('all');
  const [messageSearchResults, setMessageSearchResults] = useState<MessageSearchResult[]>([]);
  const [messageSearchLoading, setMessageSearchLoading] = useState(false);
  const [messageSearchLoadingMore, setMessageSearchLoadingMore] = useState(false);
  const [messageSearchError, setMessageSearchError] = useState<string | null>(null);
  const [messageSearchHasMore, setMessageSearchHasMore] = useState(false);
  const [activeUser, setActiveUser] = useState<Profile | null>(null);
  const [activeId, setActiveId] = useState<string | null>(null);
  const [activeMessageId, setActiveMessageId] = useState<string | null>(null);
  const [initialProfileError, setInitialProfileError] = useState<string | null>(null);
  const conversationsRequestId = useRef(0);
  const messageSearchRequestId = useRef(0);
  const visibleConversations = useMemo(
    () => filterConversations(conversations, searchQuery, unreadOnly),
    [conversations, searchQuery, unreadOnly],
  );

  const loadConversations = useCallback(async () => {
    const requestId = ++conversationsRequestId.current;
    setLoading(true);
    setConversationsError(null);
    try {
      const items = await fetchConversations();
      if (requestId === conversationsRequestId.current) setConversations(items);
    } catch (e) {
      if (requestId === conversationsRequestId.current) {
        setConversationsError(safeErrorMessage(e, 'Не удалось загрузить список чатов.'));
      }
    } finally {
      if (requestId === conversationsRequestId.current) setLoading(false);
    }
  }, []);

  useEffect(() => {
    void loadConversations();
    return () => { conversationsRequestId.current += 1; };
  }, [loadConversations]);

  useEffect(() => {
    const requestId = ++messageSearchRequestId.current;
    const query = messageSearchQuery.trim();

    if (query.length < 2) {
      setMessageSearchResults([]);
      setMessageSearchHasMore(false);
      setMessageSearchError(null);
      setMessageSearchLoading(false);
      return;
    }

    setMessageSearchResults([]);
    setMessageSearchHasMore(false);
    setMessageSearchError(null);
    setMessageSearchLoading(true);

    const debounce = window.setTimeout(() => {
      void searchMyMessages(query, messageSearchScope, 20)
        .then((results) => {
          if (requestId !== messageSearchRequestId.current) return;
          setMessageSearchResults(results);
          setMessageSearchHasMore(results.length > 0 && results[results.length - 1].has_more);
        })
        .catch((error: unknown) => {
          if (requestId === messageSearchRequestId.current) {
            setMessageSearchError(safeErrorMessage(error, 'Не удалось выполнить поиск по сообщениям.'));
          }
        })
        .finally(() => {
          if (requestId === messageSearchRequestId.current) setMessageSearchLoading(false);
        });
    }, 500);

    return () => {
      window.clearTimeout(debounce);
      messageSearchRequestId.current += 1;
    };
  }, [messageSearchQuery, messageSearchScope]);

  const loadMoreMessageResults = async () => {
    const last = messageSearchResults[messageSearchResults.length - 1];
    if (!last || !messageSearchHasMore || messageSearchLoadingMore) return;

    const requestId = messageSearchRequestId.current;
    setMessageSearchLoadingMore(true);
    setMessageSearchError(null);
    try {
      const next = await searchMyMessages(
        messageSearchQuery.trim(),
        messageSearchScope,
        20,
        { created_at: last.created_at, message_id: last.message_id },
      );
      if (requestId !== messageSearchRequestId.current) return;
      setMessageSearchResults((current) => {
        const ids = new Set(current.map((item) => item.message_id));
        return [...current, ...next.filter((item) => !ids.has(item.message_id))];
      });
      setMessageSearchHasMore(next.length > 0 && next[next.length - 1].has_more);
    } catch (error) {
      if (requestId === messageSearchRequestId.current) {
        setMessageSearchError(safeErrorMessage(error, 'Не удалось загрузить следующие результаты.'));
      }
    } finally {
      if (requestId === messageSearchRequestId.current) setMessageSearchLoadingMore(false);
    }
  };

  const openMessageResult = (result: MessageSearchResult) => {
    if (result.message_type === 'group') {
      if (result.group_id) onOpenGroup(result.group_id, result.message_id);
      return;
    }
    if (!result.other_user_id) return;

    setActiveUser({
      id: result.other_user_id,
      nickname: result.conversation_title,
      avatar_url: null,
      bio: '',
      interests: [],
      city: null,
      hidden_from_search: false,
      hidden_from_match: false,
      dm_privacy: 'all',
      created_at: '',
      updated_at: '',
    });
    setActiveId(result.other_user_id);
    setActiveMessageId(result.message_id);
  };

  const refreshConversationsSilently = useCallback(async () => {
    const requestId = ++conversationsRequestId.current;
    try {
      const items = await fetchConversations();
      if (requestId !== conversationsRequestId.current) return;
      setConversations(items);
      setConversationsError(null);
    } catch (error) {
      if (requestId === conversationsRequestId.current) {
        setConversationsError(safeErrorMessage(error, 'Не удалось обновить список чатов'));
      }
    }
  }, []);

  useEffect(() => {
    if (!user?.id) return;
    let fallbackTimer: number | null = null;

    const handleVisibilityChange = () => {
      if (document.hidden) return;
      if (fallbackTimer !== null) void refreshConversationsSilently();
    };
    document.addEventListener('visibilitychange', handleVisibilityChange);

    const startFallback = () => {
      if (fallbackTimer !== null) return;
      fallbackTimer = window.setInterval(() => {
        if (!document.hidden) void refreshConversationsSilently();
      }, 30000);
    };
    const stopFallback = () => {
      if (fallbackTimer !== null) window.clearInterval(fallbackTimer);
      fallbackTimer = null;
    };
    // Prefer Realtime. Poll every 30 seconds only while the channel is unhealthy.
    // Hidden tabs do not issue fallback requests.

    const channel = supabase
      .channel(`conversation-list-${user.id}`)
      .on('postgres_changes', {
        event: '*',
        schema: 'public',
        table: 'direct_messages',
        filter: `recipient_id=eq.${user.id}`,
      }, () => { void refreshConversationsSilently(); })
      .on('postgres_changes', {
        event: '*',
        schema: 'public',
        table: 'direct_messages',
        filter: `sender_id=eq.${user.id}`,
      }, () => { void refreshConversationsSilently(); })
      .subscribe((status) => {
        if (status === 'SUBSCRIBED') {
          stopFallback();
          void refreshConversationsSilently();
        } else if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT' || status === 'CLOSED') {
          startFallback();
        }
      });

    return () => {
      stopFallback();
      document.removeEventListener('visibilitychange', handleVisibilityChange);
      void supabase.removeChannel(channel);
    };
  }, [user?.id, refreshConversationsSilently]);

  useEffect(() => {
    if (!initialUserId) return;
    let cancelled = false;
    setInitialProfileError(null);

    void getProfile(initialUserId)
      .then((profile) => {
        if (!cancelled && profile) {
          setActiveUser(profile);
          setActiveId(profile.id);
          setActiveMessageId(initialMessageId);
        } else if (!cancelled) {
          setInitialProfileError('Профиль пользователя недоступен. Возможно, он удалён или ограничил доступ.');
        }
      })
      .catch((error: unknown) => {
        if (!cancelled) {
          setInitialProfileError(safeErrorMessage(error, 'Не удалось открыть диалог.'));
        }
      })
      .finally(() => {
        if (!cancelled) onClearInitial();
      });

    return () => { cancelled = true; };
  }, [initialUserId, initialMessageId, onClearInitial]);

  if (activeUser && activeId) {
    return (
      <ConversationView
        key={activeUser.id}
        other={activeUser}
        initialMessageId={activeMessageId}
        onBack={() => {
          setActiveUser(null);
          setActiveId(null);
          setActiveMessageId(null);
          loadConversations();
        }}
      />
    );
  }

  return (
    <div className="iskra-page mx-auto max-w-3xl px-5 py-8 sm:px-6">
      <div className="flex items-center justify-between">
        <h1 className="font-display text-2xl font-extrabold tracking-tight">Чаты</h1>
        <button
          onClick={onOpenGroups}
          className="inline-flex items-center gap-1.5 rounded-full border border-white/15 px-4 py-2 text-sm font-semibold text-white/85 transition-colors hover:bg-white/5"
        >
          <Users className="h-4 w-4" /> Сообщества
        </button>
      </div>

      <section className="mt-5 space-y-3" aria-label="Поиск по истории сообщений">
        <h2 className="text-sm font-bold text-white/85">Поиск по истории сообщений</h2>
        <label className="relative block">
          <span className="sr-only">Поиск по личным и групповым сообщениям</span>
          <Search className="pointer-events-none absolute left-3.5 top-1/2 h-4 w-4 -translate-y-1/2 text-white/40" aria-hidden="true" />
          <input
            type="search"
            value={messageSearchQuery}
            onChange={(event) => setMessageSearchQuery(event.target.value)}
            maxLength={100}
            placeholder="Найти сообщение во всех переписках"
            aria-label="Поиск по истории сообщений"
            className="w-full rounded-xl border border-white/10 bg-ink-900/60 py-3 pl-10 pr-4 text-sm text-white placeholder-white/35 outline-none transition-colors focus:border-spark-500/60 focus:ring-2 focus:ring-spark-500/20"
          />
        </label>
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="inline-flex rounded-full border border-white/10 bg-ink-900/60 p-1" role="group" aria-label="Область поиска сообщений">
            {([
              ['all', 'Везде'],
              ['direct', 'Личные'],
              ['group', 'Группы'],
            ] as const).map(([scope, label]) => (
              <button
                key={scope}
                type="button"
                aria-pressed={messageSearchScope === scope}
                onClick={() => setMessageSearchScope(scope)}
                className={`rounded-full px-3.5 py-2 text-xs font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${messageSearchScope === scope ? 'bg-spark-500 text-white' : 'text-white/60 hover:text-white'}`}
              >
                {label}
              </button>
            ))}
          </div>
          {messageSearchQuery.trim().length >= 2 && (
            <span className="text-xs tabular-nums text-white/40">
              {messageSearchResults.length} результатов
            </span>
          )}
        </div>

        {messageSearchQuery.trim().length === 1 && (
          <p className="text-xs text-white/45">Введи минимум два символа.</p>
        )}
        {messageSearchLoading && (
          <div role="status" className="flex items-center gap-2 py-2 text-xs text-white/45">
            <Loader2 className="h-4 w-4 animate-spin" /> Ищем в переписках…
          </div>
        )}
        {messageSearchError && (
          <div role="alert" className="rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
            {messageSearchError}
          </div>
        )}
        {!messageSearchLoading && messageSearchQuery.trim().length >= 2 && messageSearchResults.length === 0 && !messageSearchError && (
          <div className="rounded-2xl border border-white/10 bg-ink-900/50 px-5 py-6 text-center">
            <Search className="mx-auto h-6 w-6 text-white/30" aria-hidden="true" />
            <p className="mt-2 text-sm text-white/65">Ничего не найдено</p>
            <p className="mt-1 text-xs text-white/40">Проверь запрос или выбери другую область поиска.</p>
          </div>
        )}
        {messageSearchResults.map((result) => (
          <button
            key={result.message_id}
            type="button"
            onClick={() => openMessageResult(result)}
            className="card-hover flex w-full flex-col gap-1.5 rounded-2xl border border-white/10 bg-ink-900/55 p-3.5 text-left transition-colors hover:border-spark-500/30 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400"
          >
            <span className="flex w-full items-center justify-between gap-3">
              <span className="flex min-w-0 items-center gap-2">
                {result.message_type === 'group'
                  ? <Users className="h-4 w-4 shrink-0 text-spark-300" aria-hidden="true" />
                  : <MessageCircle className="h-4 w-4 shrink-0 text-spark-300" aria-hidden="true" />}
                <span className="truncate text-sm font-semibold text-white">{result.conversation_title}</span>
                <span className="shrink-0 rounded-full bg-white/[0.06] px-2 py-0.5 text-[10px] text-white/45">
                  {result.message_type === 'group' ? 'Группа' : 'Личный чат'}
                </span>
              </span>
              <time className="shrink-0 text-[10px] text-white/35">
                {new Date(result.created_at).toLocaleString('ru-RU', {
                  day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit',
                })}
              </time>
            </span>
            <span className="text-xs text-spark-300">{result.sender_nickname}</span>
            <span className="line-clamp-2 text-sm leading-5 text-white/70">{result.body_preview}</span>
          </button>
        ))}
        {messageSearchHasMore && !messageSearchLoading && (
          <div className="flex justify-center">
            <button
              type="button"
              onClick={() => void loadMoreMessageResults()}
              disabled={messageSearchLoadingMore}
              className="rounded-full border border-white/15 px-4 py-2 text-xs font-semibold text-white/70 transition-colors hover:bg-white/5 disabled:opacity-50"
            >
              {messageSearchLoadingMore ? 'Загрузка…' : 'Показать ещё'}
            </button>
          </div>
        )}
      </section>

      {conversations.length > 0 && (
        <section className="mt-5 space-y-3" aria-label="Поиск и фильтры чатов">
          <label className="relative block">
            <span className="sr-only">Поиск по имени собеседника или последнему сообщению</span>
            <Search className="pointer-events-none absolute left-3.5 top-1/2 h-4 w-4 -translate-y-1/2 text-white/40" aria-hidden="true" />
            <input
              type="search"
              value={searchQuery}
              onChange={(event) => setSearchQuery(event.target.value)}
              maxLength={80}
              placeholder="Имя собеседника или последнее сообщение"
              aria-label="Поиск по личным чатам"
              className="w-full rounded-xl border border-white/10 bg-ink-900/60 py-3 pl-10 pr-11 text-sm text-white placeholder-white/35 outline-none transition-colors focus:border-spark-500/60 focus:ring-2 focus:ring-spark-500/20"
            />
            {searchQuery.length > 0 && (
              <button
                type="button"
                onClick={() => setSearchQuery('')}
                aria-label="Очистить поиск по чатам"
                className="absolute right-2 top-1/2 -translate-y-1/2 rounded-full p-2 text-white/50 transition-colors hover:bg-white/10 hover:text-white focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400"
              >
                <X className="h-4 w-4" aria-hidden="true" />
              </button>
            )}
          </label>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="inline-flex rounded-full border border-white/10 bg-ink-900/60 p-1" role="group" aria-label="Фильтр личных чатов">
              <button
                type="button"
                aria-pressed={!unreadOnly}
                onClick={() => setUnreadOnly(false)}
                className={`rounded-full px-3.5 py-2 text-xs font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${!unreadOnly ? 'bg-spark-500 text-white' : 'text-white/60 hover:text-white'}`}
              >
                Все
              </button>
              <button
                type="button"
                aria-pressed={unreadOnly}
                onClick={() => setUnreadOnly(true)}
                className={`rounded-full px-3.5 py-2 text-xs font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${unreadOnly ? 'bg-spark-500 text-white' : 'text-white/60 hover:text-white'}`}
              >
                Непрочитанные
              </button>
            </div>
            <span className="text-xs tabular-nums text-white/40">
              {visibleConversations.length} из {conversations.length}
            </span>
          </div>
        </section>
      )}

      <div className="mt-4 space-y-2">
        {conversationsError && (
          <div role="alert" className="flex items-center justify-between gap-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
            <span>{conversationsError}</span>
            <button onClick={() => void loadConversations()} className="shrink-0 rounded-full border border-rose-300/30 px-3 py-1 text-xs font-semibold">Повторить</button>
          </div>
        )}
        {initialProfileError && (
          <div role="alert" className="flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
            <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
            <span>{initialProfileError}</span>
          </div>
        )}
        {loading && <p className="text-sm text-white/45">Загрузка...</p>}
        {!loading && !conversationsError && conversations.length === 0 && (
          <div className="rounded-3xl border border-white/10 bg-ink-900/50 p-10 text-center">
            <MessageCircle className="mx-auto h-10 w-10 text-white/30" />
            <p className="mt-3 text-sm text-white/55">Пока нет диалогов</p>
            <p className="mt-1 text-xs text-white/40">Найди спортсмена во вкладке «Найти» и напиши первым</p>
          </div>
        )}
        {visibleConversations.map((c) => (
          <button
            key={c.other_user_id}
            onClick={() => {
              setActiveUser({
                id: c.other_user_id,
                nickname: c.other_nickname,
                avatar_url: c.other_avatar,
                bio: '', interests: [], city: null, hidden_from_search: false, hidden_from_match: false,
                dm_privacy: 'all',
                created_at: '', updated_at: '',
              });
              setActiveId(c.other_user_id);
            }}
            className="card-hover flex w-full items-center gap-3 rounded-2xl border border-white/10 bg-ink-900/50 p-4 text-left"
          >
            <Avatar url={c.other_avatar} name={c.other_nickname} size="lg" />
            <div className="min-w-0 flex-1">
              <p className="truncate font-display text-base font-bold text-white">{c.other_nickname}</p>
              <p className="truncate text-sm text-white/55">{c.last_body}</p>
            </div>
            {c.unread > 0 && (
              <span className="flex h-6 min-w-6 items-center justify-center rounded-full bg-spark-500 px-1.5 text-xs font-bold text-white">
                {c.unread}
              </span>
            )}
          </button>
        ))}
        {!loading && !conversationsError && conversations.length > 0 && visibleConversations.length === 0 && (
          <div className="rounded-3xl border border-white/10 bg-ink-900/50 px-6 py-9 text-center">
            <Search className="mx-auto h-8 w-8 text-white/30" aria-hidden="true" />
            <p className="mt-3 text-sm font-semibold text-white/75">
              {unreadOnly && searchQuery.trim().length === 0 ? 'Непрочитанных диалогов нет' : 'Подходящие диалоги не найдены'}
            </p>
            <p className="mt-1 text-xs text-white/40">Измени запрос или сбрось фильтры.</p>
            <button
              type="button"
              onClick={() => { setSearchQuery(''); setUnreadOnly(false); }}
              className="mt-3 rounded-full border border-white/15 px-4 py-2 text-xs font-semibold text-white/70 transition-colors hover:bg-white/5 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400"
            >
              Сбросить фильтры
            </button>
          </div>
        )}
      </div>
    </div>
  );
}

function ConversationView({
  other,
  initialMessageId = null,
  onBack,
}: {
  other: Profile;
  initialMessageId?: string | null;
  onBack: () => void;
}) {
  const { user } = useAuth();
  const [messages, setMessages] = useState<DirectMessage[]>([]);
  const [hasOlder, setHasOlder] = useState(false);
  const [hasNewer, setHasNewer] = useState(false);
  const [loadingOlder, setLoadingOlder] = useState(false);
  const [loadingNewer, setLoadingNewer] = useState(false);
  const suppressScrollRef = useRef(false);
  const [text, setText] = useState('');
  const [loading, setLoading] = useState(true);
  const [sending, setSending] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [confirmDeleteId, setConfirmDeleteId] = useState<string | null>(null);
  const [reportingMessageId, setReportingMessageId] = useState<string | null>(null);
  const [reportNotice, setReportNotice] = useState<string | null>(null);
  const [deleting, setDeleting] = useState(false);
  const bottomRef = useRef<HTMLDivElement>(null);
  const targetScrollAttemptedRef = useRef(false);
  const refreshRequestId = useRef(0);
  const pendingMessageIds = useRef(new Map<string, string>());
  const sendingRef = useRef(false);

  const load = useCallback(async () => {
    setLoading(true);
    setErr(null);
    targetScrollAttemptedRef.current = false;
    try {
      const windowed = initialMessageId
        ? await fetchDirectMessagesAround(other.id, initialMessageId)
        : null;
      const list = windowed?.messages ?? await fetchDirectMessages(other.id);
      setMessages((prev) => {
        const merged = new Map(list.map((message) => [message.id, message]));
        // Preserve Realtime messages delivered while this request was pending.
        for (const message of prev) merged.set(message.id, message);
        return [...merged.values()].sort((a, b) =>
          a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
        );
      });
      setHasOlder(windowed ? windowed.hasOlder : list.length === 50);
      setHasNewer(windowed?.hasNewer ?? false);
      await markConversationRead(other.id);
    } catch (e) {
      setErr(safeErrorMessage(e, 'Не удалось загрузить сообщения.'));
    } finally {
      setLoading(false);
    }
  }, [other.id, initialMessageId]);

  const loadNewer = async () => {
    const last = messages[messages.length - 1];
    if (!last || loadingNewer) return;
    setLoadingNewer(true);
    setErr(null);
    try {
      const newer = await fetchDirectMessagesAfter(other.id, last);
      suppressScrollRef.current = true;
      setMessages((prev) => {
        const merged = new Map(prev.map((message) => [message.id, message]));
        for (const message of newer) merged.set(message.id, message);
        return [...merged.values()].sort((a, b) =>
          a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
        );
      });
      setHasNewer(newer.length === 50);
    } catch (e) {
      setErr(safeErrorMessage(e, 'Не удалось загрузить следующие сообщения.'));
    } finally {
      setLoadingNewer(false);
    }
  };

  const loadOlder = async () => {
    const first = messages[0];
    if (!first || loadingOlder) return;
    setLoadingOlder(true);
    try {
      const older = await fetchDirectMessages(other.id, first);
      suppressScrollRef.current = true;
      setMessages((prev) => [...older, ...prev]);
      setHasOlder(older.length === 50);
    } catch (e) {
      setErr(safeErrorMessage(e, 'Не удалось загрузить предыдущие сообщения.'));
    } finally {
      setLoadingOlder(false);
    }
  };

  useEffect(() => { void load(); }, [load]);

  useEffect(() => {
    let fallbackTimer: number | null = null;
    let active = true;

    const refreshVisibleMessages = async () => {
      const requestId = ++refreshRequestId.current;
      try {
        const latest = await fetchDirectMessages(other.id);
        if (!active || requestId !== refreshRequestId.current) return;
        setMessages((prev) => {
          const merged = new Map(prev.map((message) => [message.id, message]));
          for (const message of latest) merged.set(message.id, message);
          return [...merged.values()].sort((a, b) =>
            a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
          );
        });
        void markConversationRead(other.id).catch(() => undefined);
      } catch (error) {
        if (active && requestId === refreshRequestId.current) {
          setErr(safeErrorMessage(error, 'Не удалось обновить сообщения.'));
        }
      }
    };

    const handleVisibilityChange = () => {
      if (!document.hidden && fallbackTimer !== null) void refreshVisibleMessages();
    };
    document.addEventListener('visibilitychange', handleVisibilityChange);

    const startFallback = () => {
      if (fallbackTimer !== null) return;
      fallbackTimer = window.setInterval(() => {
        if (!document.hidden) void refreshVisibleMessages();
      }, 30000);
    };
    const stopFallback = () => {
      if (fallbackTimer !== null) window.clearInterval(fallbackTimer);
      fallbackTimer = null;
    };
    // Realtime is the fast path. Start a 30-second fallback only after channel failure.

    const channel = supabase
      .channel(`dm-${user?.id}-${other.id}`)
      .on(
        'postgres_changes',
        {
          event: 'INSERT',
          schema: 'public',
          table: 'direct_messages',
          filter: `recipient_id=eq.${user?.id}`,
        },
        (payload) => {
          const m = payload.new as DirectMessage;
          if (m.sender_id === other.id) {
            setMessages((prev) => mergeDirectMessage(prev, m));
            void markConversationRead(other.id).catch((error: unknown) => {
              setErr(safeErrorMessage(error, 'Не удалось отметить сообщения прочитанными.'));
            });
          }
        },
      )
      .on(
        'postgres_changes',
        {
          event: 'INSERT',
          schema: 'public',
          table: 'direct_messages',
          filter: `sender_id=eq.${user?.id}`,
        },
        (payload) => {
          const m = payload.new as DirectMessage;
          if (m.recipient_id === other.id) {
            setMessages((prev) => mergeDirectMessage(prev, m));
          }
        },
      )
      .on(
        'postgres_changes',
        {
          event: 'UPDATE',
          schema: 'public',
          table: 'direct_messages',
        },
        (payload) => {
          const m = payload.new as DirectMessage;
          if (
            (m.sender_id === other.id && m.recipient_id === user?.id) ||
            (m.sender_id === user?.id && m.recipient_id === other.id)
          ) {
            setMessages((prev) => prev.map((x) => (x.id === m.id ? m : x)));
          }
        },
      )
      .on(
        'postgres_changes',
        {
          event: 'DELETE',
          schema: 'public',
          table: 'direct_messages',
        },
        (payload) => {
          const removedId = (payload.old as { id?: string }).id;
          if (removedId) setMessages((prev) => prev.filter((message) => message.id !== removedId));
        },
      )
      .subscribe((status) => {
        if (status === 'SUBSCRIBED') {
          stopFallback();
          void refreshVisibleMessages();
        } else if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT' || status === 'CLOSED') {
          startFallback();
        }
      });
    return () => {
      active = false;
      refreshRequestId.current += 1;
      stopFallback();
      document.removeEventListener('visibilitychange', handleVisibilityChange);
      void supabase.removeChannel(channel);
    };
  }, [other.id, user?.id]);

  useEffect(() => {
    if (initialMessageId) {
      if (!targetScrollAttemptedRef.current && !loading) {
        const target = document.getElementById(`chat-message-${initialMessageId}`);
        if (target) {
          target.scrollIntoView({ behavior: 'smooth', block: 'center' });
          targetScrollAttemptedRef.current = true;
        }
      }
      suppressScrollRef.current = false;
      return;
    }
    if (suppressScrollRef.current) {
      suppressScrollRef.current = false;
      return;
    }
    bottomRef.current?.scrollIntoView({ behavior: 'smooth' });
  }, [messages, loading, initialMessageId]);

  const handleSend = async () => {
    if (sendingRef.current || sending || !text.trim()) return;
    const body = text.trim();
    const clientMessageId = pendingMessageIds.current.get(body) ?? crypto.randomUUID();
    pendingMessageIds.current.set(body, clientMessageId);

    // Realtime or a refresh may already have confirmed this exact logical send.
    const alreadyVisible = messages.some((message) => message.client_message_id === clientMessageId);
    if (alreadyVisible) {
      pendingMessageIds.current.delete(body);
      setText((current) => current === body ? '' : current);
      setErr(null);
      return;
    }

    sendingRef.current = true;
    setSending(true);
    setErr(null);
    try {
      const m = await sendDirectMessage(other.id, body, clientMessageId);
      setMessages((prev) => mergeDirectMessage(prev, m));
      if (pendingMessageIds.current.get(body) === clientMessageId) {
        pendingMessageIds.current.delete(body);
      }
      // Do not erase text typed while the network request was in flight.
      setText((current) => current === body ? '' : current);
    } catch (e) {
      // Keep both the draft and its idempotency key. Retrying the same body
      // uses the same key, so a committed-but-unacknowledged insert won't duplicate.
      setErr(safeErrorMessage(
        e,
        'Не удалось подтвердить отправку. Черновик сохранён. Нажми «Отправить» ещё раз — повтор не создаст копию сообщения.',
      ));
    } finally {
      sendingRef.current = false;
      setSending(false);
    }
  };

  const handleDelete = async () => {
    if (!confirmDeleteId) return;
    setDeleting(true);
    setErr(null);
    try {
      await deleteDirectMessage(confirmDeleteId);
      setMessages((prev) =>
        prev.map((x) =>
          x.id === confirmDeleteId ? { ...x, body: '', deleted_at: new Date().toISOString() } : x,
        ),
      );
      setConfirmDeleteId(null);
    } catch (e) {
      setErr(safeErrorMessage(e, 'Не удалось удалить сообщение.'));
    } finally {
      setDeleting(false);
    }
  };

  return (
    <div className="iskra-chat-view app-chat-view relative mx-auto flex max-w-3xl flex-col">
      {/* Header */}
      <div className="iskra-chat-header flex items-center gap-3 border-b border-white/10 px-4 py-3">
        <button type="button" onClick={onBack} aria-label="Назад к списку чатов" className="rounded-full p-1.5 text-white/70 hover:bg-white/10 hover:text-white">
          <ArrowLeft className="h-5 w-5" />
        </button>
        <Avatar url={other.avatar_url} name={other.nickname} size="md" />
        <div className="min-w-0 flex-1">
          <p className="truncate font-display text-base font-bold">{other.nickname}</p>
        </div>
        <SparkMark className="h-5 w-5" />
      </div>

      {/* Messages */}
      <div className="iskra-chat-messages app-chat-messages flex-1 space-y-2.5 overflow-y-auto px-4 py-4">
        {hasOlder && !loading && (
          <div className="flex justify-center">
            <button onClick={loadOlder} disabled={loadingOlder} className="rounded-full border border-white/15 px-4 py-2 text-xs text-white/70 disabled:opacity-50">
              {loadingOlder ? 'Загрузка…' : 'Загрузить предыдущие сообщения'}
            </button>
          </div>
        )}
        {hasNewer && !loading && (
          <div className="flex justify-center">
            <button onClick={loadNewer} disabled={loadingNewer} className="rounded-full border border-white/15 px-4 py-2 text-xs text-white/70 disabled:opacity-50">
              {loadingNewer ? 'Загрузка…' : 'Загрузить следующие сообщения'}
            </button>
          </div>
        )}
        {loading && <div className="flex justify-center py-10"><Loader2 className="h-6 w-6 animate-spin text-white/40" /></div>}
        {reportNotice && (
          <p role="status" className="rounded-xl border border-emerald-500/20 bg-emerald-500/[0.06] px-3 py-2 text-xs text-emerald-100">
            {reportNotice}
          </p>
        )}
        {err && (
          <div role="alert" className="flex flex-wrap items-center gap-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
            <AlertCircle className="h-4 w-4 shrink-0" />
            <span className="min-w-0 flex-1">{err}</span>
            <button type="button" onClick={() => void load()} disabled={loading} className="shrink-0 rounded-full border border-rose-300/30 px-3 py-1 text-xs font-semibold disabled:opacity-50">Обновить</button>
          </div>
        )}
        {!loading && !err && messages.length === 0 && (
          <div className="py-10 text-center text-sm text-white/45">
            Пока пусто. Напиши первым — поздоровайся!
          </div>
        )}
        {messages.map((m) => {
          const mine = m.sender_id === user?.id;
          const deleted = !!m.deleted_at;
          return (
            <div key={m.id} className={`group flex ${mine ? 'justify-end' : 'justify-start'}`}>
              <div className={`relative max-w-[80%] ${mine ? 'items-end' : 'items-start'}`}>
                <div
                  id={`chat-message-${m.id}`}
                  className={`iskra-chat-bubble rounded-2xl px-3.5 py-2.5 text-sm ${m.id === initialMessageId ? 'ring-2 ring-spark-300 shadow-lg shadow-spark-500/10' : ''} ${
                    deleted
                      ? 'italic text-white/40 border border-white/10 bg-white/[0.03]'
                      : mine
                        ? 'bg-gradient-to-br from-[#ff852e] to-[#f35d00] text-white'
                        : 'bg-white/10 text-white'
                  } ${mine ? 'rounded-tr-sm' : 'rounded-tl-sm'}`}
                >
                  <p className="whitespace-pre-wrap break-words">{deleted ? 'Сообщение удалено' : m.body}</p>
                  <p className={`mt-1 text-[10px] ${deleted ? 'text-white/30' : mine ? 'text-white/70' : 'text-white/45'}`}>
                    {new Date(m.created_at).toLocaleTimeString('ru-RU', { hour: '2-digit', minute: '2-digit' })}
                  </p>
                </div>
                {mine && !deleted && (
                  <button
                    type="button"
                    onClick={() => setConfirmDeleteId(m.id)}
                    className="absolute -top-2 left-0 hidden h-6 w-6 items-center justify-center rounded-full border border-white/15 bg-ink-800 text-white/55 transition-colors hover:text-rose-300 group-hover:flex"
                    title="Удалить сообщение"
                    aria-label="Удалить сообщение"
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                  </button>
                )}
                {!mine && !deleted && (
                  <button
                    type="button"
                    onClick={() => { setReportNotice(null); setReportingMessageId(m.id); }}
                    className="mt-1 inline-flex items-center gap-1 rounded-full px-2 py-1 text-[10px] text-white/40 transition-colors hover:bg-white/[0.05] hover:text-amber-200"
                    aria-label="Пожаловаться на сообщение"
                  >
                    <Flag className="h-3 w-3" /> Пожаловаться
                  </button>
                )}
              </div>
            </div>
          );
        })}
        <div ref={bottomRef} />
      </div>

      {confirmDeleteId && (
        <DeleteMessageDialog deleting={deleting} onConfirm={handleDelete} onClose={() => setConfirmDeleteId(null)} />
      )}

      {reportingMessageId && (
        <MessageReportDialog
          messageType="direct"
          messageId={reportingMessageId}
          onClose={() => setReportingMessageId(null)}
          onSubmitted={() => setReportNotice('Жалоба отправлена. Спасибо, что помогаешь поддерживать безопасность чатов.')}
        />
      )}

      {/* Composer */}
      <div className="iskra-chat-composer border-t border-white/10 p-3">
        <div className="flex items-end gap-2">
          <textarea
            value={text}
            onChange={(e) => setText(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) { e.preventDefault(); void handleSend(); }
            }}
            rows={1}
            placeholder="Сообщение..."
            className="iskra-chat-input max-h-32 flex-1 resize-none rounded-2xl border border-white/10 bg-ink-900/60 px-3.5 py-2.5 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
          />
          <button
            type="button"
            onClick={handleSend}
            aria-label="Отправить сообщение"
            disabled={sending || !text.trim()}
            className="inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-spark-500 text-white transition-transform hover:scale-105 disabled:opacity-50"
          >
            {sending ? <Loader2 className="h-5 w-5 animate-spin" /> : <Send className="h-5 w-5" />}
          </button>
        </div>
      </div>
    </div>
  );
}


function DeleteMessageDialog({ deleting, onConfirm, onClose }: {
  deleting: boolean;
  onConfirm: () => void | Promise<void>;
  onClose: () => void;
}) {
  const dialogRef = useDialogFocus<HTMLDivElement>(() => {
    if (!deleting) onClose();
  });
  return (
    <div className="absolute inset-0 z-50 flex items-end justify-center bg-black/50 p-4 backdrop-blur-sm sm:items-center"
      role="presentation"
      onClick={(event) => { if (event.target === event.currentTarget && !deleting) onClose(); }}>
      <div ref={dialogRef} role="dialog" aria-modal="true"
        aria-labelledby="delete-message-dialog-title" aria-describedby="delete-message-dialog-description"
        tabIndex={-1}
        className="w-full max-w-sm rounded-3xl border border-white/10 bg-ink-900 p-6 text-center shadow-2xl"
        onClick={(event) => event.stopPropagation()}>
        <div className="mx-auto flex h-11 w-11 items-center justify-center rounded-full bg-rose-500/15">
          <Trash2 className="h-5 w-5 text-rose-300" />
        </div>
        <h2 id="delete-message-dialog-title" className="mt-4 font-display text-lg font-bold">Удалить сообщение?</h2>
        <p id="delete-message-dialog-description" className="mt-2 text-sm text-white/55">
          Сообщение исчезнет и станет недоступным для обоих участников переписки.
        </p>
        <div className="mt-5 flex gap-2">
          <button onClick={onClose} disabled={deleting}
            className="flex-1 rounded-full border border-white/15 py-2.5 text-sm text-white/70 disabled:opacity-50">Отмена</button>
          <button onClick={() => void onConfirm()} disabled={deleting}
            className="flex-1 inline-flex items-center justify-center gap-1.5 rounded-full bg-rose-500/80 py-2.5 text-sm font-semibold text-white disabled:opacity-60">
            {deleting ? <Loader2 className="h-4 w-4 animate-spin" /> : <Trash2 className="h-4 w-4" />} Удалить
          </button>
        </div>
      </div>
    </div>
  );
}
