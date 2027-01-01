import { safeErrorMessage } from '@/lib/safeErrorMessage';
import { useDialogFocus } from '@/lib/dialogFocus';
import { useEffect, useState } from 'react';
import { useAuth } from '@/lib/authContext';
import {
  updateProfile, listBlockedUsers, unblockUser, deleteOwnAccount, listMyReports,
  type BlockedUserSummary, type MyReportSummary,
} from '@/lib/profiles';
import AvatarEditor from '@/components/AvatarEditor';
import { INTEREST_CATEGORIES, LAUNCH_CITY } from '@/lib/types';
import { supabase } from '@/lib/supabase';
import {
  Loader2, AlertCircle, Check, X, Save, LogOut, EyeOff, Eye, Handshake, MessageCircle,
  Trash2, ShieldAlert, Download,
} from 'lucide-react';
import Avatar from './Avatar';

export default function ProfilePage() {
  const { user, profile, refreshProfile, signOut } = useAuth();
  const [nickname, setNickname] = useState(profile?.nickname ?? '');
  const [bio, setBio] = useState(profile?.bio ?? '');
  const [avatar, setAvatar] = useState(profile?.avatar_url ?? '');
  const [interests, setInterests] = useState<string[]>(profile?.interests ?? []);
  const [city, setCity] = useState(profile?.city ?? LAUNCH_CITY);
  const [hidden, setHidden] = useState(profile?.hidden_from_search ?? false);
  const [hiddenMatch, setHiddenMatch] = useState(profile?.hidden_from_match ?? false);
  const [dmPrivacy, setDmPrivacy] = useState<'all' | 'matches' | 'none'>(profile?.dm_privacy ?? 'all');
  const [saving, setSaving] = useState(false);
  const [msg, setMsg] = useState<{ kind: 'ok' | 'err'; text: string } | null>(null);
  const [blocked, setBlocked] = useState<BlockedUserSummary[] | null>(null);
  const [blockedLoading, setBlockedLoading] = useState(false);
  const [blockedError, setBlockedError] = useState<string | null>(null);
  const [unblockingId, setUnblockingId] = useState<string | null>(null);
  const [myReports, setMyReports] = useState<MyReportSummary[]>([]);
  const [reportsLoading, setReportsLoading] = useState(true);
  const [reportsError, setReportsError] = useState<string | null>(null);
  const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);
  const [deletePassword, setDeletePassword] = useState('');
  const [deleteConfirmation, setDeleteConfirmation] = useState('');
  const [deleteError, setDeleteError] = useState<string | null>(null);
  const [deleting, setDeleting] = useState(false);
  const [exporting, setExporting] = useState(false);
  const [exportError, setExportError] = useState<string | null>(null);

  // Синхронизируем локальные поля при обновлении профиля из БД (обновление аватара,
  // повторный вход и т. п.), чтобы форма не показывала устаревшие значения.
  useEffect(() => {
    if (!profile) return;
    setNickname(profile.nickname);
    setBio(profile.bio);
    setAvatar(profile.avatar_url ?? '');
    setInterests(profile.interests);
    setCity(profile.city?.trim() || LAUNCH_CITY);
    setHidden(profile.hidden_from_search);
    setHiddenMatch(profile.hidden_from_match);
    setDmPrivacy(profile.dm_privacy ?? 'all');
  }, [profile]);

  useEffect(() => {
    let active = true;
    void listMyReports()
      .then((items) => { if (active) setMyReports(items); })
      .catch((error: unknown) => {
        if (active) setReportsError(safeErrorMessage(error, 'Не удалось загрузить жалобы'));
      })
      .finally(() => { if (active) setReportsLoading(false); });
    return () => { active = false; };
  }, []);

  const refreshMyReports = async () => {
    setReportsLoading(true);
    setReportsError(null);
    try {
      setMyReports(await listMyReports());
    } catch (error) {
      setReportsError(safeErrorMessage(error, 'Не удалось обновить жалобы'));
    } finally {
      setReportsLoading(false);
    }
  };

  if (!profile || !user) return null;

  const toggleInterest = (k: string) =>
    setInterests((p) => (p.includes(k) ? p.filter((x) => x !== k) : [...p, k]));

  const handleAvatarSaved = async (url: string) => {
    setMsg(null);
    try {
      await updateProfile(profile.id, { avatar_url: url });
      await refreshProfile();
      setMsg({ kind: 'ok', text: 'Аватар обновлён' });
    } catch (err) {
      setMsg({ kind: 'err', text: safeErrorMessage(err, 'Не удалось сохранить аватар.') });
    }
  };

  const handleAvatarRemoved = async () => {
    setMsg(null);
    try {
      await refreshProfile();
      setMsg({ kind: 'ok', text: 'Аватар удалён' });
    } catch (err) {
      setMsg({ kind: 'err', text: safeErrorMessage(err, 'Не удалось обновить профиль.') });
    }
  };

  const handleSave = async () => {
    setMsg(null);
    const normalizedNickname = nickname.trim();
    if (normalizedNickname.length < 3 || normalizedNickname.length > 24) {
      setMsg({ kind: 'err', text: 'Никнейм должен содержать от 3 до 24 символов' });
      return;
    }
    if (!city.trim() || city.trim().length > 64) {
      setMsg({ kind: 'err', text: 'Укажи название города длиной до 64 символов' });
      return;
    }
    if (!/^[a-zA-Z0-9_а-яА-ЯёЁ.-]+$/.test(normalizedNickname)) {
      setMsg({ kind: 'err', text: 'В никнейме допустимы буквы, цифры, _, . и -' });
      return;
    }
    setSaving(true);
    try {
      await updateProfile(profile.id, {
        nickname: normalizedNickname,
        bio: bio.trim(),
        avatar_url: avatar.trim() || null,
        interests,
        city: city.trim(),
        hidden_from_search: hidden,
        hidden_from_match: hiddenMatch,
        dm_privacy: dmPrivacy,
      });
      await refreshProfile();
      setMsg({ kind: 'ok', text: 'Профиль сохранён' });
    } catch (err) {
      const backendMessage = err instanceof Error ? err.message : '';
      const errorCode =
        typeof err === 'object' && err !== null && 'code' in err
          ? String((err as { code?: unknown }).code ?? '')
          : '';
      // The database's case-insensitive unique index is the source of truth.
      // Do not call the revoked nickname-availability RPC from the client.
      if (
        errorCode === '23505'
        || /duplicate key|unique constraint|profiles_nickname_ci_idx/i.test(backendMessage)
      ) {
        setMsg({ kind: 'err', text: 'Этот никнейм уже занят' });
      } else {
        setMsg({ kind: 'err', text: safeErrorMessage(err, 'Не удалось сохранить профиль. Проверь данные и повтори попытку.') });
      }
    } finally {
      setSaving(false);
    }
  };

  const loadBlocked = async () => {
    setBlockedLoading(true);
    setBlockedError(null);
    try {
      setBlocked(await listBlockedUsers());
    } catch (err) {
      setBlocked(null);
      setBlockedError(safeErrorMessage(err, 'Не удалось загрузить список блокировок.'));
    } finally {
      setBlockedLoading(false);
    }
  };

  const handleExportData = async () => {
    if (!user || exporting) return;
    setExporting(true);
    setExportError(null);
    try {
      const fetchAllRows = async (
        queryPage: (from: number, to: number) => PromiseLike<{
          data: Record<string, unknown>[] | null;
          error: { message: string } | null;
        }>,
      ): Promise<Record<string, unknown>[]> => {
        const rows: Record<string, unknown>[] = [];
        const pageSize = 500;
        for (let offset = 0; offset < 25000; offset += pageSize) {
          const { data, error } = await queryPage(offset, offset + pageSize - 1);
          if (error) throw new Error('Не удалось подготовить экспорт данных.');
          const page = data ?? [];
          rows.push(...page);
          if (page.length < pageSize) return rows;
        }
        throw new Error('В одном из разделов более 25 000 записей. Обратись в поддержку для полного экспорта.');
      };

      const [directMessages, memberships, ownEvents, registrations, swipes, reports, blockedUsers] = await Promise.all([
        fetchAllRows((from, to) => supabase
          .from('direct_messages')
          .select('id, sender_id, recipient_id, body, read_at, deleted_at, created_at')
          .or(`sender_id.eq.${user.id},recipient_id.eq.${user.id}`)
          .order('created_at', { ascending: true })
          .range(from, to)),
        fetchAllRows((from, to) => supabase
          .from('group_members')
          .select('group_id, user_id, is_admin, joined_at')
          .eq('user_id', user.id)
          .order('joined_at', { ascending: true })
          .range(from, to)),
        fetchAllRows((from, to) => supabase
          .from('events')
          .select('id, title, description, sport_key, starts_at, ends_at, city, organizer_name, venue_name, venue_area, status, created_at')
          .eq('created_by', user.id)
          .order('created_at', { ascending: true })
          .range(from, to)),
        fetchAllRows((from, to) => supabase
          .from('event_registrations')
          .select('id, event_id, status, created_at, updated_at')
          .eq('user_id', user.id)
          .order('created_at', { ascending: true })
          .range(from, to)),
        fetchAllRows((from, to) => supabase
          .from('match_swipes')
          .select('swiper_id, target_id, action, created_at')
          .eq('swiper_id', user.id)
          .order('created_at', { ascending: true })
          .range(from, to)),
        listMyReports(),
        listBlockedUsers(),
      ]);

      const groupIds = [...new Set(memberships
        .map((row) => row.group_id)
        .filter((value): value is string => typeof value === 'string'))];

      const [groups, groupMessages] = groupIds.length === 0
        ? [[], []] as [Record<string, unknown>[], Record<string, unknown>[]]
        : await Promise.all([
            fetchAllRows((from, to) => supabase
              .from('groups')
              .select('id, name, description, created_by, created_at, is_public, city, sport_key')
              .in('id', groupIds)
              .order('created_at', { ascending: true })
              .range(from, to)),
            fetchAllRows((from, to) => supabase
              .from('group_messages')
              .select('id, group_id, sender_id, body, message_type, created_at')
              .in('group_id', groupIds)
              .order('created_at', { ascending: true })
              .range(from, to)),
          ]);

      const bundle = {
        export_format: 'iskra-data-export-v1',
        exported_at: new Date().toISOString(),
        note: 'Данные получены через пользовательские RLS-права. Токены, пароли и служебные секреты не экспортируются.',
        profile: {
          id: profile.id,
          nickname: profile.nickname,
          bio: profile.bio,
          avatar_url: profile.avatar_url,
          interests: profile.interests,
          city: profile.city,
          hidden_from_search: profile.hidden_from_search,
          hidden_from_match: profile.hidden_from_match,
          dm_privacy: profile.dm_privacy,
          created_at: profile.created_at,
          updated_at: profile.updated_at,
        },
        direct_messages: directMessages,
        group_memberships: memberships,
        groups,
        group_messages: groupMessages,
        organized_events: ownEvents,
        event_registrations: registrations,
        match_swipes: swipes,
        profile_reports: reports,
        blocked_users: blockedUsers,
      };

      const blob = new Blob([JSON.stringify(bundle, null, 2)], { type: 'application/json;charset=utf-8' });
      const url = URL.createObjectURL(blob);
      const link = document.createElement('a');
      link.href = url;
      link.download = `iskra-data-${user.id.slice(0, 8)}-${new Date().toISOString().slice(0, 10)}.json`;
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch (error) {
      setExportError(safeErrorMessage(error, 'Не удалось подготовить экспорт данных.'));
    } finally {
      setExporting(false);
    }
  };

  const handleDeleteAccount = async (e: React.FormEvent) => {
    e.preventDefault();
    setDeleteError(null);
    if (deleteConfirmation !== 'DELETE') {
      setDeleteError('Введи DELETE, чтобы подтвердить удаление.');
      return;
    }
    if (!deletePassword) {
      setDeleteError('Введи текущий пароль аккаунта.');
      return;
    }

    setDeleting(true);
    try {
      await deleteOwnAccount(deletePassword);
      // The local Supabase session is cleared by deleteOwnAccount. AuthProvider
      // switches the app back to the signed-out screen.
    } catch (err) {
      setDeleteError(safeErrorMessage(err, 'Не удалось удалить аккаунт. Проверь подключение и повтори попытку.'));
    } finally {
      setDeleting(false);
    }
  };

  return (
    <div className="iskra-page mx-auto max-w-3xl px-5 py-8 sm:px-6">
      <h1 className="font-display text-2xl font-extrabold tracking-tight">Мой профиль</h1>

      <div className="mt-6 flex items-center gap-4">
        <div className="relative">
          <Avatar key={`${profile.id}:${profile.updated_at}`} url={avatar} name={nickname} size="xl" />
        </div>
        <div className="min-w-0 flex-1">
          <p className="font-display text-lg font-bold">{profile.nickname}</p>
          <p className="text-xs text-white/45">В Искре с {new Date(profile.created_at).toLocaleDateString('ru-RU')}</p>
          <div className="mt-2">
            <AvatarEditor
              userId={profile.id}
              currentUrl={avatar || null}
              onSaved={handleAvatarSaved}
              onRemoved={handleAvatarRemoved}
            />
          </div>
        </div>
      </div>

      <div className="mt-8 space-y-5 rounded-3xl border border-white/10 bg-ink-900/50 p-6">
        <Field label="Никнейм" value={nickname} onChange={setNickname} />
        <label className="block">
          <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Город запуска</span>
          <select
            value={city}
            onChange={(event) => setCity(event.target.value)}
            className="w-full rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-3 text-sm text-white outline-none focus:border-spark-500/60"
          >
            <option value={LAUNCH_CITY}>{LAUNCH_CITY} · первый город</option>
          </select>
          <span className="mt-1 block text-[11px] text-white/40">Первый запуск проходит в Москве. Точный адрес и геолокацию приложение не запрашивает.</span>
        </label>
        <label className="block">
          <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">О себе</span>
          <textarea
            value={bio}
            onChange={(e) => setBio(e.target.value)}
            rows={3}
            maxLength={240}
            placeholder="Пара слов о себе..."
            className="w-full resize-none rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-3 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
          />
          <span className="mt-1 block text-right text-[11px] text-white/35">{bio.length}/240</span>
        </label>

        <div>
          <span className="mb-2 block text-xs font-semibold uppercase tracking-wider text-white/55">Виды спорта и интересы</span>
          <div className="flex flex-wrap gap-2">
            {INTEREST_CATEGORIES.map((c) => {
              const on = interests.includes(c.key);
              return (
                <button
                  key={c.key}
                  onClick={() => toggleInterest(c.key)}
                  className={`inline-flex items-center gap-1.5 rounded-full border px-3.5 py-1.5 text-sm transition-all ${
                    on ? 'border-spark-500/60 bg-spark-500/20 text-white' : 'border-white/10 bg-white/5 text-white/70 hover:text-white'
                  }`}
                >
                  {on && <Check className="h-3.5 w-3.5 text-spark-300" />}
                  {c.label}
                </button>
              );
            })}
          </div>
        </div>

        <label className="flex items-center justify-between rounded-xl border border-white/10 bg-white/[0.03] px-4 py-3">
          <span className="flex items-center gap-2 text-sm text-white/80">
            {hidden ? <EyeOff className="h-4 w-4 text-spark-300" /> : <Eye className="h-4 w-4 text-spark-300" />}
            {hidden ? 'Профиль скрыт из поиска' : 'Твой профиль виден спортсменам'}
          </span>
          <button
            type="button"
            aria-label={hidden ? 'Показать профиль в поиске' : 'Скрыть профиль из поиска'}
            aria-pressed={!hidden}
            onClick={() => setHidden((v) => !v)}
            className={`relative h-6 w-11 rounded-full transition-colors ${hidden ? 'bg-white/15' : 'bg-spark-500'}`}
          >
            <span className={`absolute top-0.5 h-5 w-5 rounded-full bg-white transition-transform ${hidden ? '' : 'translate-x-5'}`} style={{ left: '2px' }} />
          </button>
        </label>

        <label className="flex items-center justify-between rounded-xl border border-white/10 bg-white/[0.03] px-4 py-3">
          <span className="flex items-center gap-2 text-sm text-white/80">
            {hiddenMatch ? <EyeOff className="h-4 w-4 text-spark-300" /> : <Handshake className="h-4 w-4 text-spark-300" />}
            Не показывать меня в подборе партнёров
          </span>
          <button
            onClick={() => setHiddenMatch((v) => !v)}
            className={`relative h-6 w-11 rounded-full transition-colors ${hiddenMatch ? 'bg-white/15' : 'bg-spark-500'}`}
          >
            <span className={`absolute top-0.5 h-5 w-5 rounded-full bg-white transition-transform ${hiddenMatch ? 'translate-x-5' : ''}`} style={{ left: '2px' }} />
          </button>
        </label>
        <p className="-mt-2 text-[11px] text-white/40">
          Включи, чтобы твой профиль не попадал в подбор спортивных партнёров.
        </p>

        <div className="rounded-xl border border-white/10 bg-white/[0.03] p-4">
          <span className="block text-xs font-semibold uppercase tracking-wider text-white/55">Спортивный профиль</span>
          <p className="mt-2 text-sm leading-relaxed text-white/55">
            Выбери виды спорта и интересы, которыми хочешь делиться с сообществом. Школа и класс не собираются и не показываются в спортивном профиле.
          </p>
        </div>

        {/* Настройки приватности сообщений */}
        <div className="rounded-xl border border-white/10 bg-white/[0.03] p-4">
          <span className="flex items-center gap-2 text-xs font-semibold uppercase tracking-wider text-white/55">
            <MessageCircle className="h-3.5 w-3.5 text-spark-300" /> Кто может написать мне первым
          </span>
          <div className="mt-3 flex flex-col gap-2">
            {([
              { value: 'all', label: 'Все пользователи' },
              { value: 'matches', label: 'Только от взаимных спортивных партнёров' },
              { value: 'none', label: 'Никто (только если я писал первым)' },
            ] as const).map((opt) => (
              <label
                key={opt.value}
                className={`flex items-center gap-3 rounded-xl border px-3.5 py-2.5 text-sm cursor-pointer transition-colors ${
                  dmPrivacy === opt.value
                    ? 'border-spark-500/60 bg-spark-500/10 text-white'
                    : 'border-white/10 bg-ink-900/40 text-white/70 hover:text-white'
                }`}
              >
                <input
                  type="radio"
                  name="dmPrivacy"
                  checked={dmPrivacy === opt.value}
                  onChange={() => setDmPrivacy(opt.value)}
                  className="sr-only"
                />
                <span className={`h-4 w-4 rounded-full border-2 ${dmPrivacy === opt.value ? 'border-spark-400 bg-spark-400' : 'border-white/30'}`} />
                {opt.label}
              </label>
            ))}
          </div>
          <p className="mt-2 text-[11px] text-white/40">
            Настройка применяется на сервере — никто не сможет обойти её.
          </p>
        </div>

        {msg && (
          <div className={`flex items-start gap-2 rounded-xl border px-3.5 py-2.5 text-sm ${
            msg.kind === 'ok' ? 'border-emerald-400/30 bg-emerald-400/10 text-emerald-200' : 'border-rose-500/30 bg-rose-500/10 text-rose-200'
          }`}>
            {msg.kind === 'err' ? <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" /> : <Check className="mt-0.5 h-4 w-4 shrink-0" />}
            <span>{msg.text}</span>
          </div>
        )}

        <button
          onClick={handleSave}
          disabled={saving}
          className="inline-flex items-center gap-2 rounded-full bg-spark-500 px-6 py-3 text-sm font-semibold text-white transition-transform hover:scale-105 disabled:opacity-70"
        >
          {saving ? <Loader2 className="h-4 w-4 animate-spin" /> : <Save className="h-4 w-4" />}
          Сохранить
        </button>
      </div>

      <div className="mt-6 rounded-3xl border border-white/10 bg-ink-900/50 p-6">
        <div className="flex items-center justify-between">
          <h2 className="font-display text-lg font-bold">Заблокированные</h2>
          {blocked === null ? (
            <button onClick={loadBlocked} disabled={blockedLoading} className="text-sm text-spark-300 hover:underline disabled:opacity-50">
              {blockedLoading ? 'Загрузка...' : 'Показать'}
            </button>
          ) : (
            <button onClick={() => { setBlocked(null); setBlockedError(null); }} className="text-sm text-spark-300 hover:underline">
              Скрыть
            </button>
          )}
        </div>
        {blockedError && (
          <p role="alert" className="mt-4 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
            {blockedError}
          </p>
        )}
        {blocked && (
          <div className="mt-4 space-y-2">
            {blocked.length === 0 && <p className="text-sm text-white/45">Список пуст</p>}
            {blocked.map((b) => (
              <div key={b.id} className="flex items-center gap-3 rounded-xl border border-white/10 bg-white/[0.03] px-3 py-2.5">
                <Avatar url={b.avatar_url} name={b.nickname} size="xs" />
                <span className="min-w-0 flex-1 truncate text-sm text-white">{b.nickname || 'Удалённый пользователь'}</span>
                <button
                  disabled={unblockingId === b.id}
                  onClick={async () => {
                    setBlockedError(null);
                    setUnblockingId(b.id);
                    try {
                      await unblockUser(b.id);
                      setBlocked((list) => (list ?? []).filter((x) => x.id !== b.id));
                    } catch (err) {
                      setBlockedError(safeErrorMessage(err, 'Не удалось разблокировать пользователя.'));
                    } finally {
                      setUnblockingId(null);
                    }
                  }}
                  className="inline-flex items-center gap-1 rounded-full border border-white/15 px-3 py-1 text-xs text-white/70 transition-colors hover:text-white disabled:cursor-not-allowed disabled:opacity-50"
                >
                  <X className="h-3.5 w-3.5" /> {unblockingId === b.id ? '...' : 'Разблокировать'}
                </button>
              </div>
            ))}
          </div>
        )}
      </div>

      <section className="mt-6 rounded-3xl border border-white/10 bg-ink-900/50 p-6">
        <div className="flex items-center justify-between gap-3">
          <div>
            <h2 className="font-display text-lg font-bold">Мои жалобы</h2>
            <p className="mt-1 text-xs text-white/45">Здесь видны отправленные обращения и их статус.</p>
          </div>
          <button onClick={() => void refreshMyReports()} disabled={reportsLoading} className="text-sm text-spark-300 hover:underline disabled:opacity-50">
            {reportsLoading ? 'Загрузка...' : 'Обновить'}
          </button>
        </div>
        {reportsError && <p role="alert" className="mt-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3 py-2 text-sm text-rose-200">{reportsError}</p>}
        {!reportsLoading && !reportsError && myReports.length === 0 && <p className="mt-4 text-sm text-white/45">Ты ещё не отправлял жалобы.</p>}
        <div className="mt-4 space-y-2">
          {myReports.map((report) => {
            const status = ({
              new: 'Новая · в очереди',
              open: 'Новая · в очереди',
              reviewing: 'На проверке',
              resolved: 'Решена',
              dismissed: 'Отклонена',
            } as const)[report.status] ?? report.status;
            return (
              <div key={report.id} className="rounded-xl border border-white/10 bg-white/[0.03] px-3.5 py-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="rounded-full bg-spark-500/15 px-2.5 py-1 text-xs font-semibold text-spark-200">{status}</span>
                  <time className="text-[11px] text-white/40">{new Date(report.created_at).toLocaleString('ru-RU')}</time>
                </div>
                <p className="mt-2 text-sm text-white/75">{report.reason}</p>
              </div>
            );
          })}
        </div>
      </section>

      <section className="mt-6 rounded-3xl border border-white/10 bg-ink-900/50 p-6">
        <div className="flex items-start gap-3">
          <Download className="mt-0.5 h-5 w-5 shrink-0 text-spark-300" />
          <div className="min-w-0 flex-1">
            <h2 className="font-display text-lg font-bold">Экспорт моих данных</h2>
            <p className="mt-2 text-sm leading-6 text-white/55">
              Скачай JSON с профилем, доступными личными и групповыми сообщениями, сообществами, собственными матчами и жалобами.
              Экспорт включает переписку и должен храниться в безопасном месте.
            </p>
            {exportError && <p role="alert" className="mt-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3 py-2 text-sm text-rose-200">{exportError}</p>}
            <button
              type="button"
              onClick={() => void handleExportData()}
              disabled={exporting}
              className="mt-4 inline-flex items-center gap-2 rounded-full border border-white/15 px-4 py-2.5 text-sm font-semibold text-white/85 transition-colors hover:bg-white/5 disabled:opacity-50"
            >
              {exporting ? <Loader2 className="h-4 w-4 animate-spin" /> : <Download className="h-4 w-4" />}
              {exporting ? 'Готовим файл…' : 'Скачать JSON'}
            </button>
          </div>
        </div>
      </section>

      <section className="mt-6 rounded-3xl border border-rose-500/25 bg-rose-500/[0.04] p-6">
        <div className="flex items-start gap-3">
          <ShieldAlert className="mt-0.5 h-5 w-5 shrink-0 text-rose-300" />
          <div className="min-w-0 flex-1">
            <h2 className="font-display text-lg font-bold text-white">Удаление аккаунта</h2>
            <p className="mt-2 text-sm leading-6 text-white/60">
              Удаление необратимо. Будут удалены профиль, аватар, блокировки,
              взаимные интересы, переписки, жалобы и сообщества, созданные этим аккаунтом.
              Сообщения и созданные сообщества могут исчезнуть из истории других участников.
            </p>
            <button
              type="button"
              onClick={() => {
                setDeleteError(null);
                setDeletePassword('');
                setDeleteConfirmation('');
                setDeleteDialogOpen(true);
              }}
              className="mt-4 inline-flex items-center gap-2 rounded-full border border-rose-400/40 px-4 py-2.5 text-sm font-semibold text-rose-200 transition-colors hover:bg-rose-500/10"
            >
              <Trash2 className="h-4 w-4" /> Удалить мой аккаунт
            </button>
          </div>
        </div>
      </section>

      <button
        onClick={signOut}
        className="mt-6 inline-flex items-center gap-2 rounded-full border border-white/15 px-5 py-2.5 text-sm font-semibold text-white/80 transition-colors hover:bg-white/5 hover:text-white"
      >
        <LogOut className="h-4 w-4" /> Выйти
      </button>

      <p className="mt-8 text-xs text-white/35">
        Правила сообщества: будь дружелюбным, без оскорблений и спама. Нарушения модерируются по жалобам.
      </p>

      {deleteDialogOpen && (
        <DeleteAccountDialog
          userEmail={user.email ?? ''}
          password={deletePassword}
          onPasswordChange={setDeletePassword}
          confirmation={deleteConfirmation}
          onConfirmationChange={setDeleteConfirmation}
          error={deleteError}
          deleting={deleting}
          onClose={() => setDeleteDialogOpen(false)}
          onSubmit={handleDeleteAccount}
        />
      )}
    </div>
  );
}

type DeleteAccountDialogProps = {
  userEmail: string;
  password: string;
  onPasswordChange: (value: string) => void;
  confirmation: string;
  onConfirmationChange: (value: string) => void;
  error: string | null;
  deleting: boolean;
  onClose: () => void;
  onSubmit: (event: React.FormEvent<HTMLFormElement>) => void;
};

function DeleteAccountDialog({
  userEmail, password, onPasswordChange, confirmation, onConfirmationChange,
  error, deleting, onClose, onSubmit,
}: DeleteAccountDialogProps) {
  const dialogRef = useDialogFocus<HTMLFormElement>(() => {
    if (!deleting) onClose();
  });

  return (
    <div className="fixed inset-0 z-[120] flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm"
      role="presentation"
      onClick={(event) => { if (event.target === event.currentTarget && !deleting) onClose(); }}>
      <form ref={dialogRef} role="dialog" aria-modal="true"
        aria-labelledby="delete-account-dialog-title" aria-describedby="delete-account-dialog-description"
        tabIndex={-1} onSubmit={onSubmit} onClick={(event) => event.stopPropagation()}
        className="mobile-dialog w-full max-w-md rounded-3xl border border-rose-500/25 bg-ink-900 p-6 shadow-2xl">
        <div className="flex items-start gap-3">
          <ShieldAlert className="mt-0.5 h-6 w-6 shrink-0 text-rose-300" />
          <div>
            <h2 id="delete-account-dialog-title" className="font-display text-xl font-bold">Подтверди удаление</h2>
            <p id="delete-account-dialog-description" className="mt-1 text-sm text-white/55">Аккаунт {userEmail} будет удалён без возможности восстановления.</p>
          </div>
        </div>
        <label className="mt-5 block">
          <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Текущий пароль</span>
          <input type="password" value={password} onChange={(event) => onPasswordChange(event.target.value)}
            autoComplete="current-password" required disabled={deleting}
            className="w-full rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none focus:border-rose-400/60 disabled:opacity-60"
            placeholder="Введи пароль аккаунта" />
        </label>
        <label className="mt-4 block">
          <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Напиши DELETE для подтверждения</span>
          <input value={confirmation} onChange={(event) => onConfirmationChange(event.target.value)}
            autoComplete="off" required disabled={deleting}
            className="w-full rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none focus:border-rose-400/60 disabled:opacity-60"
            placeholder="DELETE" />
        </label>
        {error && <p role="alert" className="mt-4 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">{error}</p>}
        <div className="mt-6 flex gap-2">
          <button type="button" onClick={onClose} disabled={deleting}
            className="flex-1 rounded-full border border-white/15 py-3 text-sm font-semibold text-white/75 disabled:opacity-50">Отмена</button>
          <button type="submit" disabled={deleting || confirmation !== 'DELETE' || !password}
            className="inline-flex flex-1 items-center justify-center gap-2 rounded-full bg-rose-600 py-3 text-sm font-semibold text-white disabled:cursor-not-allowed disabled:opacity-50">
            {deleting ? <Loader2 className="h-4 w-4 animate-spin" /> : <Trash2 className="h-4 w-4" />} Удалить навсегда
          </button>
        </div>
      </form>
    </div>
  );
}

function Field({
  label, value, onChange, placeholder,
}: { label: string; value: string; onChange: (v: string) => void; placeholder?: string }) {
  return (
    <label className="block">
      <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">{label}</span>
      <input
        value={value}
        onChange={(e) => onChange(e.target.value)}
        placeholder={placeholder}
        className="w-full rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-3 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
      />
    </label>
  );
}
