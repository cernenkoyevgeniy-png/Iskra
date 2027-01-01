import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useDialogFocus } from '@/lib/dialogFocus';
import { useAuth } from '@/lib/authContext';
import {
  listMyGroups, createGroup, getGroup, listGroupMembers, addGroupMember,
  removeGroupMember, setGroupAdmin, leaveGroup, fetchGroupMessages, fetchGroupMessagesAround,
  fetchGroupMessagesAfter, markMyGroupMessagesRead, sendGroupMessage,
  searchPublicGroups, joinGroup, type PublicGroup,
  listMyInvitations, acceptInvitation, declineInvitation, type GroupInvitation,
} from '@/lib/groups';
import { searchProfiles } from '@/lib/profiles';
import { LAUNCH_CITY, SPORT_CATEGORIES, type Group, type GroupMessage, type Profile } from '@/lib/types';
import { supabase } from '@/lib/supabase';
import {
  Send, ArrowLeft, Loader2, AlertCircle, Users, Plus, X, Search, Crown,
  UserMinus, Shield, LogOut, Check, Globe, Lock, UserPlus, Mail, MapPin, Flag,
} from 'lucide-react';
import Avatar from './Avatar';
import MessageReportDialog from './MessageReportDialog';

type GroupMemberLite = { user_id: string; is_admin: boolean };

function getErrorMessage(error: unknown, fallback: string): string {
  // Database/provider details are diagnostic information, not user-facing copy.
  void error;
  return fallback;
}

type View = 'my' | 'discover' | 'invites';

type GroupsPageProps = {
  onBack: () => void;
  initialGroupId?: string | null;
  initialMessageId?: string | null;
  onInitialGroupHandled?: () => void;
  onActivityRead?: () => void | Promise<void>;
};

export default function GroupsPage({
  onBack,
  initialGroupId = null,
  initialMessageId = null,
  onInitialGroupHandled,
  onActivityRead,
}: GroupsPageProps) {
  const { profile } = useAuth();
  const launchCity = profile?.city?.trim() || LAUNCH_CITY;
  const [view, setView] = useState<View>('my');
  const [groups, setGroups] = useState<(Group & { member_count: number })[]>([]);
  const [loading, setLoading] = useState(true);
  const [creating, setCreating] = useState(false);
  const [savingGroup, setSavingGroup] = useState(false);
  const [name, setName] = useState('');
  const [sportKey, setSportKey] = useState('volleyball');
  const [desc, setDesc] = useState('');
  const [isPublic, setIsPublic] = useState(true);
  const [err, setErr] = useState<string | null>(null);
  const [activeGroup, setActiveGroup] = useState<Group | null>(null);
  const [activeInitialMessageId, setActiveInitialMessageId] = useState<string | null>(null);
  const [openingGroupId, setOpeningGroupId] = useState<string | null>(null);
  const [invitations, setInvitations] = useState<GroupInvitation[]>([]);
  const initialOpenHandledRef = useRef<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setErr(null);

    // One failed side request (for example, invitations) must not hide
    // the groups list that loaded successfully.
    const [groupsResult, invitationsResult] = await Promise.allSettled([
      listMyGroups(),
      listMyInvitations(),
    ]);
    const loadErrors: string[] = [];

    if (groupsResult.status === 'fulfilled') {
      setGroups(groupsResult.value);
    } else {
      loadErrors.push(`Не удалось загрузить сообщества: ${getErrorMessage(groupsResult.reason, 'ошибка сервера')}`);
    }

    if (invitationsResult.status === 'fulfilled') {
      setInvitations(invitationsResult.value);
    } else {
      loadErrors.push(`Не удалось загрузить приглашения: ${getErrorMessage(invitationsResult.reason, 'ошибка сервера')}`);
    }

    setErr(loadErrors.length > 0 ? loadErrors.join(' ') : null);
    setLoading(false);
  }, []);

  useEffect(() => { void load(); }, [load]);

  const handleOpenGroup = useCallback(async (groupId: string, messageId: string | null = null) => {
    if (openingGroupId) return;
    setOpeningGroupId(groupId);
    setErr(null);
    try {
      const full = await getGroup(groupId);
      if (!full) throw new Error('Сообщество больше недоступно.');
      setActiveInitialMessageId(messageId);
      setActiveGroup(full);
    } catch (error) {
      setErr(getErrorMessage(error, 'Не удалось открыть сообщество. Проверь подключение и повтори попытку.'));
    } finally {
      setOpeningGroupId(null);
    }
  }, [openingGroupId]);

  useEffect(() => {
    if (!initialGroupId || initialOpenHandledRef.current === initialGroupId) return;
    initialOpenHandledRef.current = initialGroupId;
    void handleOpenGroup(initialGroupId, initialMessageId).finally(() => onInitialGroupHandled?.());
  }, [handleOpenGroup, initialGroupId, initialMessageId, onInitialGroupHandled]);

  const handleCreate = async () => {
    const groupName = name.trim();
    if (!groupName || savingGroup) return;

    setSavingGroup(true);
    setErr(null);
    try {
      const createdGroup = await createGroup(groupName, desc, isPublic, sportKey, launchCity);
      setName('');
      setSportKey('volleyball');
      setDesc('');
      setIsPublic(true);
      setCreating(false);
      setView('my');

      // Open the group returned by the atomic RPC immediately. The group is
      // usable even if a separate list refresh later encounters an error.
      setActiveGroup(createdGroup);
    } catch (e) {
      setErr(getErrorMessage(e, 'Не удалось создать сообщество. Проверь подключение и повтори попытку.'));
    } finally {
      setSavingGroup(false);
    }
  };

  if (activeGroup) {
    return (
      <GroupChatView
        group={activeGroup}
        initialMessageId={activeInitialMessageId}
        onBack={() => { setActiveGroup(null); setActiveInitialMessageId(null); load(); }}
        onActivityRead={onActivityRead}
      />
    );
  }

  return (
    <div className="iskra-page mx-auto max-w-3xl px-5 py-8 sm:px-6">
      <div className="flex items-center justify-between">
        <div className="flex items-center gap-2">
          <button type="button" onClick={onBack} aria-label="Назад к сообществам" className="rounded-full p-1.5 text-white/70 hover:bg-white/10 hover:text-white">
            <ArrowLeft className="h-5 w-5" />
          </button>
          <h1 className="font-display text-2xl font-extrabold tracking-tight">Сообщества</h1>
        </div>
        <button
          onClick={() => setCreating((v) => !v)}
          className="inline-flex items-center gap-1.5 rounded-full bg-spark-500 px-4 py-2 text-sm font-semibold text-white transition-transform hover:scale-105"
        >
          <Plus className="h-4 w-4" /> Создать
        </button>
      </div>

      {err && (
        <div role="alert" className="mt-4 flex flex-wrap items-center gap-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
          <AlertCircle className="h-4 w-4 shrink-0" />
          <span className="min-w-0 flex-1">{err}</span>
          <button
            type="button"
            onClick={() => void load()}
            disabled={loading}
            className="shrink-0 rounded-full border border-rose-300/30 px-3 py-1.5 text-xs font-semibold text-rose-100 disabled:opacity-50"
          >
            Повторить
          </button>
        </div>
      )}

      {creating && (
        <div className="mt-5 rounded-3xl border border-white/10 bg-ink-900/50 p-5">
          <input
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Название сообщества"
            maxLength={100}
            className="w-full rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-3 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
          />
          <p className="mt-2 inline-flex items-center gap-1 text-xs text-white/45"><MapPin className="h-3 w-3" />Город сообщества: {launchCity}</p>
          <label className="mt-3 block">
            <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Вид спорта</span>
            <select
              value={sportKey}
              onChange={(event) => setSportKey(event.target.value)}
              className="w-full rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-3 text-sm text-white outline-none focus:border-spark-500/60"
            >
              {SPORT_CATEGORIES.map((sport) => (
                <option key={sport.key} value={sport.key}>{sport.label}</option>
              ))}
            </select>
          </label>
          <textarea
            value={desc}
            onChange={(e) => setDesc(e.target.value)}
            rows={2}
            maxLength={500}
            placeholder="Описание (необязательно)"
            className="mt-3 w-full resize-none rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-3 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
          />
          {/* Тип сообщества */}
          <div className="mt-4">
            <span className="mb-2 block text-xs font-semibold uppercase tracking-wider text-white/55">Тип сообщества</span>
            <div className="flex gap-2">
              <button
                onClick={() => setIsPublic(true)}
                className={`flex flex-1 items-center gap-2 rounded-xl border px-3.5 py-3 text-sm transition-all ${
                  isPublic
                    ? 'border-spark-500/60 bg-spark-500/15 text-white'
                    : 'border-white/10 bg-white/[0.03] text-white/70 hover:text-white'
                }`}
              >
                <Globe className="h-4 w-4 shrink-0" />
                <div className="text-left">
                  <p className="font-semibold">Публичная</p>
                  <p className="text-[11px] text-white/45">Любой может найти и вступить</p>
                </div>
              </button>
              <button
                onClick={() => setIsPublic(false)}
                className={`flex flex-1 items-center gap-2 rounded-xl border px-3.5 py-3 text-sm transition-all ${
                  !isPublic
                    ? 'border-spark-500/60 bg-spark-500/15 text-white'
                    : 'border-white/10 bg-white/[0.03] text-white/70 hover:text-white'
                }`}
              >
                <Lock className="h-4 w-4 shrink-0" />
                <div className="text-left">
                  <p className="font-semibold">Частная</p>
                  <p className="text-[11px] text-white/45">Только по приглашению</p>
                </div>
              </button>
            </div>
          </div>
          <div className="mt-3 flex gap-2">
            <button onClick={() => setCreating(false)} className="flex-1 rounded-full border border-white/15 py-2.5 text-sm text-white/70">Отмена</button>
            <button onClick={handleCreate} disabled={savingGroup || !name.trim()} className="flex-1 rounded-full bg-spark-500 py-2.5 text-sm font-semibold text-white disabled:opacity-50">{savingGroup ? 'Создаём…' : 'Создать'}</button>
          </div>
        </div>
      )}

      {/* Вкладки */}
      {!creating && (
        <div className="mt-5 inline-flex rounded-full border border-white/10 bg-ink-900/60 p-1">
          <button
            onClick={() => setView('my')}
            className={`inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-sm font-semibold transition-all ${
              view === 'my' ? 'bg-spark-500 text-white' : 'text-white/60 hover:text-white'
            }`}
          >
            <Users className="h-4 w-4" /> Мои сообщества
          </button>
          <button
            onClick={() => setView('discover')}
            className={`inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-sm font-semibold transition-all ${
              view === 'discover' ? 'bg-spark-500 text-white' : 'text-white/60 hover:text-white'
            }`}
          >
            <Search className="h-4 w-4" /> Поиск
          </button>
          <button
            onClick={() => setView('invites')}
            className={`inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-sm font-semibold transition-all ${
              view === 'invites' ? 'bg-spark-500 text-white' : 'text-white/60 hover:text-white'
            }`}
          >
            <Mail className="h-4 w-4" /> Приглашения
            {invitations.length > 0 && (
              <span className="rounded-full bg-spark-500 px-1.5 text-[10px] font-bold text-white">{invitations.length}</span>
            )}
          </button>
        </div>
      )}

      {view === 'my' && (
        <div className="mt-6 space-y-2">
          {loading && <p className="text-sm text-white/45">Загрузка...</p>}
          {!loading && !err && groups.length === 0 && (
            <div className="rounded-3xl border border-white/10 bg-ink-900/50 p-10 text-center">
              <Users className="mx-auto h-10 w-10 text-white/30" />
              <p className="mt-3 text-sm text-white/55">Пока нет сообществ</p>
              <p className="mt-1 text-xs text-white/40">Создай свою или найди публичную во вкладке «Поиск»</p>
            </div>
          )}
          {groups.map((g) => (
            <button
              key={g.id}
              onClick={() => void handleOpenGroup(g.id)}
              disabled={openingGroupId !== null}
              aria-busy={openingGroupId === g.id}
              className="card-hover flex w-full items-center gap-3 rounded-2xl border border-white/10 bg-ink-900/50 p-4 text-left disabled:cursor-wait disabled:opacity-70"
            >
              <div className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl bg-spark-500/35">
                <Users className="h-6 w-6 text-white" />
              </div>
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-1.5">
                  <p className="truncate font-display text-base font-bold text-white">{g.name}</p>
                  {g.is_public ? (
                    <Globe className="h-3.5 w-3.5 shrink-0 text-spark-300" />
                  ) : (
                    <Lock className="h-3.5 w-3.5 shrink-0 text-white/40" />
                  )}
                </div>
                {g.description && <p className="truncate text-sm text-white/55">{g.description}</p>}
              <p className="mt-1 flex items-center gap-1 text-[11px] text-white/45"><MapPin className="h-3 w-3" />{SPORT_CATEGORIES.find((sport) => sport.key === g.sport_key)?.label ?? 'Спорт'} · {g.city || 'Город не указан'}</p>
                
              </div>
              <span className="rounded-full bg-white/10 px-2.5 py-1 text-xs text-white/70">{g.member_count}</span>
            </button>
          ))}
        </div>
      )}

      {view === 'discover' && <DiscoverView onJoined={load} city={launchCity} />}

      {view === 'invites' && (
        <InvitationsView
          invitations={invitations}
          onRespond={load}
        />
      )}
    </div>
  );
}

function DiscoverView({ onJoined, city }: { onJoined: () => Promise<void> | void; city: string }) {
  const [query, setQuery] = useState('');
  const [sportFilter, setSportFilter] = useState('all');
  const [results, setResults] = useState<PublicGroup[]>([]);
  const [loading, setLoading] = useState(false);
  const [joining, setJoining] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [searched, setSearched] = useState(false);
  const requestId = useRef(0);
  const selectedSport = SPORT_CATEGORIES.find((sport) => sport.key === sportFilter);
  const visibleResults = results;

  const search = useCallback(async () => {
    const currentRequest = ++requestId.current;
    setLoading(true);
    setErr(null);
    try {
      const list = await searchPublicGroups(query, 30, city, sportFilter === 'all' ? undefined : sportFilter);
      if (currentRequest === requestId.current) {
        setResults(list);
        setSearched(true);
      }
    } catch (e) {
      if (currentRequest === requestId.current) {
        setErr(getErrorMessage(e, 'Не удалось выполнить поиск групп.'));
      }
    } finally {
      if (currentRequest === requestId.current) setLoading(false);
    }
  }, [query, city, sportFilter]);

  useEffect(() => {
    const timer = window.setTimeout(() => { void search(); }, 250);
    return () => {
      window.clearTimeout(timer);
      requestId.current += 1;
    };
  }, [search]);

  const handleJoin = async (groupId: string) => {
    setJoining(groupId);
    setErr(null);
    try {
      await joinGroup(groupId);
      // Re-read server state instead of guessing the member count. Another
      // tab/session may have joined this group at the same time.
      await search();
      await onJoined();
    } catch (e) {
      setErr(getErrorMessage(e, 'Не удалось вступить в группу. Попробуй позже.'));
    } finally {
      setJoining(null);
    }
  };

  return (
    <div className="mt-6">
      <div className="relative">
        <Search className="absolute left-3.5 top-1/2 h-4 w-4 -translate-y-1/2 text-white/40" />
        <input
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="Поиск публичных сообществ по названию..."
          className="w-full rounded-xl border border-white/10 bg-ink-900/60 py-3 pl-10 pr-3.5 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
        />
      </div>

      <label className="mt-3 block">
        <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Вид спорта</span>
        <select
          value={sportFilter}
          onChange={(event) => setSportFilter(event.target.value)}
          className="w-full rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-3 text-sm text-white outline-none focus:border-spark-500/60"
        >
          <option value="all">Все виды спорта</option>
          {SPORT_CATEGORIES.map((sport) => (
            <option key={sport.key} value={sport.key}>{sport.label}</option>
          ))}
        </select>
      </label>
      <p className="mt-2 inline-flex items-center gap-1 text-xs text-white/45"><MapPin className="h-3 w-3" />Публичные сообщества в городе: {city}</p>

      {err && (
        <div className="mt-4 flex items-center gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
          <AlertCircle className="h-4 w-4 shrink-0" /> {err}
        </div>
      )}

      <div className="mt-4 space-y-2">
        {loading && <div className="flex justify-center py-6"><Loader2 className="h-6 w-6 animate-spin text-white/40" /></div>}
        {!loading && searched && visibleResults.length === 0 && (
          <div className="rounded-3xl border border-white/10 bg-ink-900/50 p-10 text-center">
            <Search className="mx-auto h-10 w-10 text-white/30" />
            <p className="mt-3 text-sm text-white/55">{selectedSport ? `Пока нет сообществ по направлению «${selectedSport?.label ?? "выбранному виду спорта"}»` : "Ничего не найдено"}</p>
            <p className="mt-1 text-xs text-white/40">Попробуй другой запрос или создай своё сообщество</p>
          </div>
        )}
        {visibleResults.map((g) => (
          <div
            key={g.id}
            className="flex items-center gap-3 rounded-2xl border border-white/10 bg-ink-900/50 p-4"
          >
            <div className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl bg-spark-500/35">
              <Users className="h-6 w-6 text-white" />
            </div>
            <div className="min-w-0 flex-1">
              <div className="flex items-center gap-1.5">
                <p className="truncate font-display text-base font-bold text-white">{g.name}</p>
                <Globe className="h-3.5 w-3.5 shrink-0 text-spark-300" />
              </div>
              {g.description && <p className="truncate text-sm text-white/55">{g.description}</p>}
              <p className="mt-0.5 text-[11px] text-white/40">{g.member_count} участников</p>
            </div>
            {g.is_member ? (
              <span className="inline-flex items-center gap-1 rounded-full bg-spark-500/20 px-3 py-1.5 text-xs font-semibold text-spark-200">
                <Check className="h-3.5 w-3.5" /> Состою
              </span>
            ) : (
              <button
                onClick={() => handleJoin(g.id)}
                disabled={joining === g.id}
                className="inline-flex items-center gap-1.5 rounded-full bg-spark-500 px-4 py-2 text-xs font-semibold text-white transition-transform hover:scale-105 disabled:opacity-50"
              >
                {joining === g.id ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <UserPlus className="h-3.5 w-3.5" />}
                Вступить
              </button>
            )}
          </div>
        ))}
      </div>
    </div>
  );
}

function mergeGroupMessage(
  current: (GroupMessage & { sender_nickname: string })[],
  incoming: GroupMessage,
  nickname: string,
): (GroupMessage & { sender_nickname: string })[] {
  const merged = new Map(current.map((message) => [message.id, message]));
  merged.set(incoming.id, { ...incoming, sender_nickname: nickname });
  return [...merged.values()].sort((a, b) =>
    a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
  );
}

function GroupChatView({
  group,
  initialMessageId = null,
  onBack,
  onActivityRead,
}: {
  group: Group;
  initialMessageId?: string | null;
  onBack: () => void;
  onActivityRead?: () => void | Promise<void>;
}) {
  const { user } = useAuth();
  const [messages, setMessages] = useState<(GroupMessage & { sender_nickname: string })[]>([]);
  const [hasOlder, setHasOlder] = useState(false);
  const [hasNewer, setHasNewer] = useState(false);
  const [loadingOlder, setLoadingOlder] = useState(false);
  const [loadingNewer, setLoadingNewer] = useState(false);
  const suppressScrollRef = useRef(false);
  const [members, setMembers] = useState<(GroupMemberLite & { nickname: string; avatar_url: string | null })[]>([]);
  const memberNamesRef = useRef<Map<string, string>>(new Map());
  const [text, setText] = useState('');
  const [loading, setLoading] = useState(true);
  const [sending, setSending] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [reportingMessageId, setReportingMessageId] = useState<string | null>(null);
  const [reportNotice, setReportNotice] = useState<string | null>(null);
  const [showMembers, setShowMembers] = useState(false);
  const [inviteOpen, setInviteOpen] = useState(false);
  const bottomRef = useRef<HTMLDivElement>(null);
  const targetScrollAttemptedRef = useRef(false);
  const refreshRequestId = useRef(0);
  const pendingMessageIds = useRef(new Map<string, string>());
  const sendingRef = useRef(false);

  const markVisibleMessagesRead = useCallback(async () => {
    if (!user?.id || document.visibilityState === 'hidden') return;
    try {
      const marked = await markMyGroupMessagesRead(group.id);
      if (marked > 0) void onActivityRead?.();
    } catch {
      setErr('Сообщения загружены, но не удалось обновить отметки прочтения. Попробуй обновить чат.');
    }
  }, [group.id, onActivityRead, user?.id]);

  const me = members.find((m) => m.user_id === user?.id);
  const isAdmin = !!me?.is_admin;
  const existingMemberIds = useMemo(
    () => new Set(members.map((member) => member.user_id)),
    [members],
  );

  const load = useCallback(async () => {
    setLoading(true);
    setErr(null);
    targetScrollAttemptedRef.current = false;
    try {
      const messageRequest = initialMessageId
        ? fetchGroupMessagesAround(group.id, initialMessageId)
        : fetchGroupMessages(group.id).then((messages) => ({
            messages,
            hasOlder: messages.length === 50,
            hasNewer: false,
          }));
      const [messagesResult, membersResult] = await Promise.allSettled([
        messageRequest,
        listGroupMembers(group.id),
      ]);

      if (messagesResult.status === 'rejected') {
        throw messagesResult.reason;
      }

      const messageWindow = messagesResult.value;
      const msgs = messageWindow.messages;
      const mems = membersResult.status === 'fulfilled' ? membersResult.value : [];
      const memMap = new Map(mems.map((m) => [m.user_id, m.nickname]));
      memberNamesRef.current = memMap;

      setMessages((prev) => {
        const merged = new Map(msgs.map((message) => [
          message.id,
          { ...message, sender_nickname: memMap.get(message.sender_id) ?? 'Участник' },
        ]));
        // Preserve messages delivered by Realtime while the initial load was pending.
        for (const message of prev) merged.set(message.id, message);
        return [...merged.values()].sort((a, b) =>
          a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
        );
      });
      setHasOlder(messageWindow.hasOlder);
      setHasNewer(messageWindow.hasNewer);
      setMembers(mems.map((m) => ({
        user_id: m.user_id,
        is_admin: m.is_admin,
        nickname: m.nickname,
        avatar_url: m.avatar_url,
      })));

      const warnings: string[] = [];
      if (membersResult.status === 'rejected') {
        warnings.push(`История сообщений загружена, но список участников недоступен: ${getErrorMessage(membersResult.reason, 'ошибка загрузки')}.`);
      }
      try {
        const marked = await markMyGroupMessagesRead(group.id);
        if (marked > 0) void onActivityRead?.();
      } catch {
        warnings.push('Сообщения загружены, но не удалось обновить отметки прочтения.');
      }
      setErr(warnings.length > 0 ? warnings.join(' ') : null);
    } catch (e) {
      setErr(getErrorMessage(e, 'Не удалось загрузить сообщения сообщества.'));
    } finally {
      setLoading(false);
    }
  }, [group.id, initialMessageId, onActivityRead]);

  const loadNewer = async () => {
    const last = messages[messages.length - 1];
    if (!last || loadingNewer) return;
    setLoadingNewer(true);
    setErr(null);
    try {
      const newer = await fetchGroupMessagesAfter(group.id, last);
      const names = new Map(members.map((member) => [member.user_id, member.nickname]));
      suppressScrollRef.current = true;
      setMessages((prev) => {
        const merged = new Map(prev.map((message) => [message.id, message]));
        for (const message of newer) {
          merged.set(message.id, {
            ...message,
            sender_nickname: names.get(message.sender_id) ?? 'Участник',
          });
        }
        return [...merged.values()].sort((a, b) =>
          a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
        );
      });
      setHasNewer(newer.length === 50);
    } catch (error) {
      setErr(getErrorMessage(error, 'Не удалось загрузить следующие сообщения группы.'));
    } finally {
      setLoadingNewer(false);
    }
  };

  const loadOlder = async () => {
    const first = messages[0];
    if (!first || loadingOlder) return;
    setLoadingOlder(true);
    setErr(null);
    try {
      const older = await fetchGroupMessages(group.id, first);
      const names = new Map(members.map((member) => [member.user_id, member.nickname]));
      suppressScrollRef.current = true;
      setMessages((prev) => [...older.map((m) => ({ ...m, sender_nickname: names.get(m.sender_id) ?? 'Участник' })), ...prev]);
      setHasOlder(older.length === 50);
    } catch (e) {
      setErr(getErrorMessage(e, 'Не удалось загрузить старые сообщения группы.'));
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
        const latest = await fetchGroupMessages(group.id);
        if (!active || requestId !== refreshRequestId.current) return;
        const names = memberNamesRef.current;
        setMessages((prev) => {
          const merged = new Map(prev.map((message) => [message.id, message]));
          for (const message of latest) {
            merged.set(message.id, {
              ...message,
              sender_nickname: names.get(message.sender_id) ?? 'Участник',
            });
          }
          return [...merged.values()].sort((a, b) =>
            a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
          );
        });
        if (latest.some((row) => row.sender_id !== user?.id && row.message_type === 'user')) {
          void markVisibleMessagesRead();
        }
      } catch (error) {
        if (active && requestId === refreshRequestId.current) {
          setErr(getErrorMessage(error, 'Не удалось обновить сообщения сообщества.'));
        }
      }
    };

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
    const handleVisibilityChange = () => {
      if (!document.hidden) void refreshVisibleMessages();
    };
    document.addEventListener('visibilitychange', handleVisibilityChange);
    // Realtime is primary. Poll at a low rate only while the channel is unhealthy.

    const channel = supabase
      .channel(`group-${group.id}`)
      .on(
        'postgres_changes',
        { event: 'INSERT', schema: 'public', table: 'group_messages', filter: `group_id=eq.${group.id}` },
        (payload) => {
          const m = payload.new as GroupMessage;
          const nickname = memberNamesRef.current.get(m.sender_id) ?? 'Участник';
          setMessages((prev) => mergeGroupMessage(prev, m, nickname));
          if (m.sender_id !== user?.id && m.message_type === 'user') {
            void markVisibleMessagesRead();
          }
        },
      )
      .on(
        'postgres_changes',
        { event: 'DELETE', schema: 'public', table: 'group_messages', filter: `group_id=eq.${group.id}` },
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
  }, [group.id, markVisibleMessagesRead, user?.id]);

  useEffect(() => {
    if (initialMessageId) {
      if (!targetScrollAttemptedRef.current && !loading) {
        const target = document.getElementById(`group-message-${initialMessageId}`);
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

    if (messages.some((message) => message.client_message_id === clientMessageId)) {
      pendingMessageIds.current.delete(body);
      setText((current) => current === body ? '' : current);
      setErr(null);
      return;
    }

    sendingRef.current = true;
    setSending(true);
    setErr(null);
    try {
      const m = await sendGroupMessage(group.id, body, clientMessageId);
      setMessages((prev) => mergeGroupMessage(prev, m, 'ты'));
      if (pendingMessageIds.current.get(body) === clientMessageId) {
        pendingMessageIds.current.delete(body);
      }
      // Preserve text typed while the previous request was in flight.
      setText((current) => current === body ? '' : current);
    } catch (e) {
      // Keep the draft and idempotency key for a safe retry after a timeout.
      setErr(getErrorMessage(
        e,
        'Не удалось подтвердить отправку. Черновик сохранён. Нажми «Отправить» ещё раз — повтор не создаст копию сообщения.',
      ));
    } finally {
      sendingRef.current = false;
      setSending(false);
    }
  };

  return (
    <div className="iskra-chat-view app-chat-view mx-auto flex max-w-3xl flex-col">
      <div className="iskra-chat-header flex items-center gap-3 border-b border-white/10 px-4 py-3">
        <button onClick={onBack} className="rounded-full p-1.5 text-white/70 hover:bg-white/10 hover:text-white">
          <ArrowLeft className="h-5 w-5" />
        </button>
        <div className="flex h-10 w-10 items-center justify-center rounded-2xl bg-spark-500/35">
          <Users className="h-5 w-5 text-white" />
        </div>
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-1.5">
            <p className="truncate font-display text-base font-bold">{group.name}</p>
            {group.is_public ? (
              <Globe className="h-3.5 w-3.5 shrink-0 text-spark-300" />
            ) : (
              <Lock className="h-3.5 w-3.5 shrink-0 text-white/40" />
            )}
          </div>
          <p className="text-xs text-white/45">{members.length} участников</p>
        </div>
        <button type="button" onClick={() => setShowMembers((v) => !v)} aria-label={showMembers ? "Скрыть участников" : "Показать участников"} className="rounded-full p-1.5 text-white/70 hover:bg-white/10 hover:text-white">
          <Users className="h-5 w-5" />
        </button>
      </div>

      <div className="iskra-chat-messages app-chat-messages flex-1 overflow-y-auto px-4 py-4">
        <div className="space-y-2.5">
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
          {err && (
            <div role="alert" className="flex flex-wrap items-center gap-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
              <AlertCircle className="h-4 w-4 shrink-0" />
              <span className="min-w-0 flex-1">{err}</span>
              <button type="button" onClick={() => void load()} disabled={loading} className="shrink-0 rounded-full border border-rose-300/30 px-3 py-1 text-xs font-semibold disabled:opacity-50">Обновить</button>
            </div>
          )}
          {!loading && !err && messages.length === 0 && <p className="py-10 text-center text-sm text-white/45">Напиши первым в сообществе</p>}
          {reportNotice && (
            <p role="status" className="rounded-xl border border-emerald-500/20 bg-emerald-500/[0.06] px-3 py-2 text-xs text-emerald-100">
              {reportNotice}
            </p>
          )}
          {messages.map((m) => {
            if (m.message_type === 'system') {
              return (
                <div id={`group-message-${m.id}`} key={m.id} className="flex justify-center py-1">
                  <span className="max-w-[90%] rounded-full border border-white/10 bg-white/[0.04] px-3 py-1.5 text-center text-xs text-white/50">
                    {m.body}
                  </span>
                </div>
              );
            }
            const mine = m.sender_id === user?.id;
            return (
              <div id={`group-message-${m.id}`} key={m.id} className={`flex ${mine ? 'justify-end' : 'justify-start'}`}>
                <div className="max-w-[80%]">
                  <div className={`iskra-chat-bubble rounded-2xl px-3.5 py-2.5 text-sm ${m.id === initialMessageId ? 'ring-2 ring-spark-300 shadow-lg shadow-spark-500/10' : ''} ${mine ? 'rounded-tr-sm bg-gradient-to-br from-[#ff852e] to-[#f35d00] text-white' : 'rounded-tl-sm bg-white/10 text-white'}`}>
                    {!mine && <p className="mb-0.5 text-[11px] font-semibold text-spark-300">{m.sender_nickname}</p>}
                    <p className="whitespace-pre-wrap break-words">{m.body}</p>
                    <p className={`mt-1 text-[10px] ${mine ? 'text-white/70' : 'text-white/45'}`}>
                      {new Date(m.created_at).toLocaleTimeString('ru-RU', { hour: '2-digit', minute: '2-digit' })}
                    </p>
                  </div>
                  {!mine && (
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
      </div>

      <div className="iskra-chat-composer border-t border-white/10 p-3">
        <div className="flex items-end gap-2">
          <textarea
            value={text}
            onChange={(e) => setText(e.target.value)}
            onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) { e.preventDefault(); void handleSend(); } }}
            rows={1}
            placeholder="Сообщение в чат сообщества..."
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

      {reportingMessageId && (
        <MessageReportDialog
          messageType="group"
          messageId={reportingMessageId}
          onClose={() => setReportingMessageId(null)}
          onSubmitted={() => setReportNotice('Жалоба отправлена. Спасибо, что помогаешь поддерживать безопасность сообществ.')}
        />
      )}

      {showMembers && (
        <MembersPanel
          group={group}
          members={members}
          isAdmin={isAdmin}
          meId={user?.id ?? ''}
          onClose={() => setShowMembers(false)}
          onInvite={() => setInviteOpen(true)}
          onRefresh={load}
          onLeave={onBack}
        />
      )}

      {inviteOpen && (
        <InviteModal group={group} existingIds={existingMemberIds} onClose={() => setInviteOpen(false)} onInvited={load} />
      )}
    </div>
  );
}

function MembersPanel({
  group, members, isAdmin, meId, onClose, onInvite, onRefresh, onLeave,
}: {
  group: Group;
  members: (GroupMemberLite & { nickname: string; avatar_url: string | null })[];
  isAdmin: boolean;
  meId: string;
  onClose: () => void;
  onInvite: () => void;
  onRefresh: () => Promise<void> | void;
  onLeave: () => void;
}) {
  const [actionError, setActionError] = useState<string | null>(null);
  const [busyAction, setBusyAction] = useState<string | null>(null);
  const dialogRef = useDialogFocus<HTMLDivElement>(onClose);

  const handleRemove = async (uid: string) => {
    if (uid === meId || busyAction) return;
    setBusyAction(uid);
    setActionError(null);
    try {
      await removeGroupMember(group.id, uid);
      await onRefresh();
    } catch (error) {
      setActionError(getErrorMessage(error, 'Не удалось удалить участника. Возможно, он уже вышел или является создателем сообщества.'));
    } finally {
      setBusyAction(null);
    }
  };
  const handleToggleAdmin = async (uid: string, val: boolean) => {
    if (busyAction) return;
    setBusyAction(uid);
    setActionError(null);
    try {
      await setGroupAdmin(group.id, uid, val);
      await onRefresh();
    } catch (error) {
      setActionError(getErrorMessage(error, 'Не удалось изменить права участника. Возможно, он уже покинул сообщество.'));
    } finally {
      setBusyAction(null);
    }
  };
  const handleLeave = async () => {
    if (busyAction) return;
    setBusyAction('leave');
    setActionError(null);
    try {
      await leaveGroup(group.id);
      onLeave();
    } catch (error) {
      setActionError(getErrorMessage(error, 'Не удалось покинуть сообщество.'));
      setBusyAction(null);
    }
  };

  return (
    <div
      className="fixed inset-0 z-[60] flex items-end justify-center bg-black/60 backdrop-blur-sm sm:items-center sm:p-4"
      role="presentation"
      onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}
    >
      <div ref={dialogRef} role="dialog" aria-modal="true" aria-labelledby="group-members-dialog-title" tabIndex={-1}
        className="mobile-sheet w-full max-w-md rounded-t-3xl border border-white/10 bg-ink-900 p-6 shadow-2xl sm:rounded-3xl"
        onClick={(e) => e.stopPropagation()}>
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2">
            <h2 id="group-members-dialog-title" className="font-display text-lg font-bold">Участники ({members.length})</h2>
            {group.is_public ? (
              <span className="inline-flex items-center gap-1 rounded-full bg-spark-500/15 px-2 py-0.5 text-[11px] font-semibold text-spark-200">
                <Globe className="h-3 w-3" /> Публичная
              </span>
            ) : (
              <span className="inline-flex items-center gap-1 rounded-full bg-white/10 px-2 py-0.5 text-[11px] font-semibold text-white/60">
                <Lock className="h-3 w-3" /> Частная
              </span>
            )}
          </div>
          <button onClick={onClose} className="rounded-full p-1.5 text-white/55 hover:bg-white/10"><X className="h-5 w-5" /></button>
        </div>
        {isAdmin && (
          <button onClick={onInvite} className="mt-4 inline-flex w-full items-center justify-center gap-2 rounded-full bg-spark-500 px-5 py-2.5 text-sm font-semibold text-white">
            <Plus className="h-4 w-4" /> Пригласить
          </button>
        )}
        {group.is_public && (
          <p className="mt-3 text-[11px] text-white/40">
            Публичное сообщество: его может найти любой пользователь и вступить самостоятельно. Приглашение нужно только для частных групп.
          </p>
        )}
        {actionError && (
          <p role="alert" className="mt-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3 py-2 text-sm text-rose-200">
            {actionError}
          </p>
        )}
        <div className="mt-4 space-y-2">
          {members.map((m) => (
            <div key={m.user_id} className="flex items-center gap-3 rounded-xl border border-white/10 bg-white/[0.03] px-3 py-2.5">
              <Avatar url={m.avatar_url} name={m.nickname} size="sm" />
              <span className="flex-1 text-sm text-white">{m.nickname}{m.user_id === meId && ' (вы)'}</span>
              {m.is_admin && <Crown className="h-4 w-4 text-ember-400" />}
              {isAdmin && m.user_id !== meId && (
                <>
                  <button onClick={() => void handleToggleAdmin(m.user_id, !m.is_admin)} disabled={busyAction !== null} className="rounded-full p-1 text-white/55 hover:text-white disabled:opacity-40" title="Админ">
                    <Shield className="h-4 w-4" />
                  </button>
                  <button
                    type="button"
                    onClick={() => void handleRemove(m.user_id)}
                    disabled={busyAction !== null || m.user_id === group.created_by}
                    aria-label={m.user_id === group.created_by ? 'Нельзя исключить создателя сообщества' : 'Исключить участника'}
                    className="rounded-full p-1 text-white/55 hover:text-rose-300 disabled:cursor-not-allowed disabled:opacity-40"
                    title={m.user_id === group.created_by ? 'Создателя нельзя исключить — он может покинуть сообщество сам' : 'Исключить участника'}
                  >
                    <UserMinus className="h-4 w-4" />
                  </button>
                </>
              )}
            </div>
          ))}
        </div>
        <button onClick={() => void handleLeave()} disabled={busyAction !== null} className="mt-5 inline-flex w-full items-center justify-center gap-2 rounded-full border border-white/15 py-2.5 text-sm text-white/80 hover:bg-white/5 disabled:opacity-50">
          <LogOut className="h-4 w-4" /> Покинуть сообщество
        </button>
      </div>
    </div>
  );
}

function InviteModal({
  group, existingIds, onClose, onInvited,
}: {
  group: Group;
  existingIds: Set<string>;
  onClose: () => void;
  onInvited: () => Promise<void> | void;
}) {
  const [query, setQuery] = useState('');
  const [results, setResults] = useState<Profile[]>([]);
  const [loading, setLoading] = useState(false);
  const [inviting, setInviting] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const requestId = useRef(0);
  const dialogRef = useDialogFocus<HTMLDivElement>(onClose);

  const search = useCallback(async () => {
    const currentRequest = ++requestId.current;
    setLoading(true);
    setError(null);
    try {
      const list = await searchProfiles({ query, limit: 20 });
      if (currentRequest === requestId.current) {
        setResults(list.filter((p) => !existingIds.has(p.id)));
      }
    } catch (cause) {
      if (currentRequest === requestId.current) {
        setError(getErrorMessage(cause, 'Не удалось найти пользователей.'));
      }
    } finally {
      if (currentRequest === requestId.current) setLoading(false);
    }
  }, [query, existingIds]);

  useEffect(() => {
    const timer = window.setTimeout(() => { void search(); }, 250);
    return () => {
      window.clearTimeout(timer);
      requestId.current += 1;
    };
  }, [search]);

  const invite = async (uid: string) => {
    if (inviting) return;
    setInviting(uid);
    setError(null);
    try {
      await addGroupMember(group.id, uid);
      await onInvited();
      onClose();
    } catch (cause) {
      setError(getErrorMessage(cause, 'Не удалось отправить приглашение.'));
    } finally {
      setInviting(null);
    }
  };

  return (
    <div
      className="fixed inset-0 z-[70] flex items-end justify-center bg-black/60 backdrop-blur-sm sm:items-center sm:p-4"
      role="presentation"
      onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}
    >
      <div ref={dialogRef} role="dialog" aria-modal="true" aria-labelledby="group-invite-dialog-title" tabIndex={-1}
        className="mobile-sheet w-full max-w-md rounded-t-3xl border border-white/10 bg-ink-900 p-6 shadow-2xl sm:rounded-3xl"
        onClick={(e) => e.stopPropagation()}>
        <div className="flex items-center justify-between">
          <h2 id="group-invite-dialog-title" className="font-display text-lg font-bold">Пригласить в сообщество</h2>
          <button onClick={onClose} className="rounded-full p-1.5 text-white/55 hover:bg-white/10"><X className="h-5 w-5" /></button>
        </div>
        <div className="relative mt-4">
          <Search className="absolute left-3.5 top-1/2 h-4 w-4 -translate-y-1/2 text-white/40" />
          <input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Поиск по нику..."
            className="w-full rounded-xl border border-white/10 bg-ink-900/60 py-3 pl-10 pr-3.5 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
          />
        </div>
        {error && <p role="alert" className="mt-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3 py-2 text-sm text-rose-200">{error}</p>}
        <div className="mt-4 max-h-[45dvh] space-y-2 overflow-y-auto">
          {loading && <p className="text-sm text-white/45">Загрузка...</p>}
          {!loading && results.length === 0 && <p className="text-sm text-white/45">Никого не найдено</p>}
          {results.map((p) => (
            <div key={p.id} className="flex items-center gap-3 rounded-xl border border-white/10 bg-white/[0.03] px-3 py-2.5">
              <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-spark-500/35 text-sm font-bold uppercase text-white">{p.nickname[0]}</div>
              <span className="flex-1 text-sm text-white">{p.nickname}</span>
              <button
                onClick={() => void invite(p.id)}
                disabled={inviting === p.id}
                className="inline-flex items-center gap-1 rounded-full bg-spark-500/80 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-50"
              >
                {inviting === p.id ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Check className="h-3.5 w-3.5" />} Пригласить
              </button>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}

function InvitationsView({
  invitations,
  onRespond,
}: {
  invitations: GroupInvitation[];
  onRespond: () => Promise<void> | void;
}) {
  const [busy, setBusy] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);

  const handleAccept = async (id: string) => {
    setBusy(id);
    setErr(null);
    try {
      await acceptInvitation(id);
      await onRespond();
    } catch (e) {
      setErr(getErrorMessage(e, 'Не удалось обработать приглашение. Попробуй позже.'));
    } finally {
      setBusy(null);
    }
  };

  const handleDecline = async (id: string) => {
    setBusy(id);
    setErr(null);
    try {
      await declineInvitation(id);
      await onRespond();
    } catch (e) {
      setErr(getErrorMessage(e, 'Не удалось обработать приглашение. Попробуй позже.'));
    } finally {
      setBusy(null);
    }
  };

  return (
    <div className="mt-6 space-y-2">
      {err && (
        <div className="flex items-center gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
          <AlertCircle className="h-4 w-4 shrink-0" /> {err}
        </div>
      )}
      {invitations.length === 0 && (
        <div className="rounded-3xl border border-white/10 bg-ink-900/50 p-10 text-center">
          <Mail className="mx-auto h-10 w-10 text-white/30" />
          <p className="mt-3 text-sm text-white/55">Нет приглашений</p>
        </div>
      )}
      {invitations.map((inv) => (
        <div
          key={inv.id}
          className="flex items-center gap-3 rounded-2xl border border-white/10 bg-ink-900/50 p-4"
        >
          <div className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl bg-spark-500/35">
            <Users className="h-6 w-6 text-white" />
          </div>
          <div className="min-w-0 flex-1">
            <p className="truncate font-display text-base font-bold text-white">{inv.group_name}</p>
            <p className="text-xs text-white/55">
              Приглашение от <span className="text-spark-300">{inv.inviter_nickname}</span>
            </p>
          </div>
          <button
            onClick={() => handleDecline(inv.id)}
            disabled={busy !== null}
            className="inline-flex items-center gap-1 rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/70 hover:text-white disabled:opacity-50"
          >
            {busy === inv.id ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <X className="h-3.5 w-3.5" />}
            Отклонить
          </button>
          <button
            onClick={() => handleAccept(inv.id)}
            disabled={busy !== null}
            className="inline-flex items-center gap-1 rounded-full bg-spark-500 px-3 py-2 text-xs font-semibold text-white disabled:opacity-50"
          >
            {busy === inv.id ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Check className="h-3.5 w-3.5" />}
            Принять
          </button>
        </div>
      ))}
    </div>
  );
}
