import { useEffect, useState } from 'react';
import { useAuth } from '@/lib/authContext';
import {
  updateProfile, listBlockedUsers, unblockUser, deleteOwnAccount, listMyReports,
  type BlockedUserSummary, type MyReportSummary,
} from '@/lib/profiles';
import AvatarEditor from '@/components/AvatarEditor';
import { INTEREST_CATEGORIES } from '@/lib/types';
import {
  Loader2, AlertCircle, Check, X, Save, LogOut, EyeOff, Eye, School, Lock, Heart, MessageCircle,
  Trash2, ShieldAlert,
} from 'lucide-react';
import Avatar from './Avatar';

export default function ProfilePage() {
  const { user, profile, refreshProfile, signOut } = useAuth();
  const [nickname, setNickname] = useState(profile?.nickname ?? '');
  const [bio, setBio] = useState(profile?.bio ?? '');
  const [avatar, setAvatar] = useState(profile?.avatar_url ?? '');
  const [interests, setInterests] = useState<string[]>(profile?.interests ?? []);
  const [hidden, setHidden] = useState(profile?.hidden_from_search ?? false);
  const [hiddenMatch, setHiddenMatch] = useState(profile?.hidden_from_match ?? false);
  const [school, setSchool] = useState(profile?.school ?? '');
  const [grade, setGrade] = useState(profile?.grade ?? '');
  const [showSchool, setShowSchool] = useState(profile?.show_school ?? false);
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

  // Синхронизируем локальные поля при обновлении профиля из БД (обновление аватара,
  // повторный вход и т. п.), чтобы форма не показывала устаревшие значения.
  useEffect(() => {
    if (!profile) return;
    setNickname(profile.nickname);
    setBio(profile.bio);
    setAvatar(profile.avatar_url ?? '');
    setInterests(profile.interests);
    setHidden(profile.hidden_from_search);
    setHiddenMatch(profile.hidden_from_match);
    setSchool(profile.school ?? '');
    setGrade(profile.grade ?? '');
    setShowSchool(profile.show_school);
    setDmPrivacy(profile.dm_privacy ?? 'all');
  }, [profile]);

  useEffect(() => {
    let active = true;
    void listMyReports()
      .then((items) => { if (active) setMyReports(items); })
      .catch((error: unknown) => {
        if (active) setReportsError(error instanceof Error ? error.message : 'Не удалось загрузить жалобы');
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
      setReportsError(error instanceof Error ? error.message : 'Не удалось обновить жалобы');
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
      setMsg({ kind: 'err', text: err instanceof Error ? err.message : 'Не удалось сохранить аватар' });
    }
  };

  const handleAvatarRemoved = async () => {
    setMsg(null);
    try {
      await refreshProfile();
      setMsg({ kind: 'ok', text: 'Аватар удалён' });
    } catch (err) {
      setMsg({ kind: 'err', text: err instanceof Error ? err.message : 'Не удалось обновить профиль' });
    }
  };

  const handleSave = async () => {
    setMsg(null);
    const normalizedNickname = nickname.trim();
    if (normalizedNickname.length < 3 || normalizedNickname.length > 24) {
      setMsg({ kind: 'err', text: 'Никнейм должен содержать от 3 до 24 символов' });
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
        hidden_from_search: hidden,
        hidden_from_match: hiddenMatch,
        school: school.trim() || null,
        grade: grade.trim() || null,
        show_school: showSchool,
        dm_privacy: dmPrivacy,
      });
      await refreshProfile();
      setMsg({ kind: 'ok', text: 'Профиль сохранён' });
    } catch (err) {
      const errorMessage = err instanceof Error ? err.message : 'Ошибка сохранения';
      const errorCode =
        typeof err === 'object' && err !== null && 'code' in err
          ? String((err as { code?: unknown }).code ?? '')
          : '';
      // The database's case-insensitive unique index is the source of truth.
      // Do not call the revoked nickname-availability RPC from the client.
      if (
        errorCode === '23505'
        || /duplicate key|unique constraint|profiles_nickname_ci_idx/i.test(errorMessage)
      ) {
        setMsg({ kind: 'err', text: 'Этот никнейм уже занят' });
      } else {
        setMsg({ kind: 'err', text: errorMessage });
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
      setBlockedError(err instanceof Error ? err.message : 'Не удалось загрузить список блокировок');
    } finally {
      setBlockedLoading(false);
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
      setDeleteError(err instanceof Error ? err.message : 'Не удалось удалить аккаунт');
    } finally {
      setDeleting(false);
    }
  };

  return (
    <div className="mx-auto max-w-3xl px-5 py-8 sm:px-6">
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
          <span className="mb-2 block text-xs font-semibold uppercase tracking-wider text-white/55">Интересы</span>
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
            Скрыть из поиска
          </span>
          <button
            onClick={() => setHidden((v) => !v)}
            className={`relative h-6 w-11 rounded-full transition-colors ${hidden ? 'bg-spark-500' : 'bg-white/15'}`}
          >
            <span className={`absolute top-0.5 h-5 w-5 rounded-full bg-white transition-transform ${hidden ? 'translate-x-5' : ''}`} style={{ left: '2px' }} />
          </button>
        </label>

        <label className="flex items-center justify-between rounded-xl border border-white/10 bg-white/[0.03] px-4 py-3">
          <span className="flex items-center gap-2 text-sm text-white/80">
            {hiddenMatch ? <EyeOff className="h-4 w-4 text-spark-300" /> : <Heart className="h-4 w-4 text-spark-300" />}
            Не участвовать в Искра Match
          </span>
          <button
            onClick={() => setHiddenMatch((v) => !v)}
            className={`relative h-6 w-11 rounded-full transition-colors ${hiddenMatch ? 'bg-spark-500' : 'bg-white/15'}`}
          >
            <span className={`absolute top-0.5 h-5 w-5 rounded-full bg-white transition-transform ${hiddenMatch ? 'translate-x-5' : ''}`} style={{ left: '2px' }} />
          </button>
        </label>
        <p className="-mt-2 text-[11px] text-white/40">
          Включи, чтобы твои карточки не появлялись у других в Искра Match.
        </p>

        {/* Школа и класс */}
        <div className="rounded-xl border border-white/10 bg-white/[0.03] p-4">
          <span className="flex items-center gap-2 text-xs font-semibold uppercase tracking-wider text-white/55">
            <School className="h-3.5 w-3.5 text-spark-300" /> Школа и класс
          </span>
          <div className="mt-3 flex flex-col gap-2 sm:flex-row">
            <input
              value={school}
              onChange={(e) => setSchool(e.target.value)}
              placeholder="Название школы"
              className="flex-1 rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-2.5 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
            />
            <input
              value={grade}
              onChange={(e) => setGrade(e.target.value)}
              placeholder="Класс (напр. 7А)"
              className="flex-1 rounded-xl border border-white/10 bg-ink-900/60 px-3.5 py-2.5 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60"
            />
          </div>
          <label className="mt-3 flex items-center justify-between rounded-xl border border-white/10 bg-ink-900/40 px-3.5 py-2.5">
            <span className="flex items-center gap-2 text-sm text-white/80">
              {showSchool ? <Eye className="h-4 w-4 text-spark-300" /> : <Lock className="h-4 w-4 text-white/50" />}
              Показывать школу и класс другим
            </span>
            <button
              onClick={() => setShowSchool((v) => !v)}
              className={`relative h-6 w-11 rounded-full transition-colors ${showSchool ? 'bg-spark-500' : 'bg-white/15'}`}
            >
              <span className={`absolute top-0.5 h-5 w-5 rounded-full bg-white transition-transform ${showSchool ? 'translate-x-5' : ''}`} style={{ left: '2px' }} />
            </button>
          </label>
          <p className="mt-2 text-[11px] text-white/40">
            По умолчанию школа и класс скрыты. При включении эти сведения будут отображаться другим пользователям в профиле и карточках.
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
              { value: 'matches', label: 'Только из взаимных матчей' },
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
          className="inline-flex items-center gap-2 rounded-full bg-gradient-to-r from-spark-500 to-rose-500 px-6 py-3 text-sm font-semibold text-white transition-transform hover:scale-105 disabled:opacity-70"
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
                      setBlockedError(err instanceof Error ? err.message : 'Не удалось разблокировать пользователя');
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

      <section className="mt-6 rounded-3xl border border-rose-500/25 bg-rose-500/[0.04] p-6">
        <div className="flex items-start gap-3">
          <ShieldAlert className="mt-0.5 h-5 w-5 shrink-0 text-rose-300" />
          <div className="min-w-0 flex-1">
            <h2 className="font-display text-lg font-bold text-white">Удаление аккаунта</h2>
            <p className="mt-2 text-sm leading-6 text-white/60">
              Удаление необратимо. Будут удалены профиль, аватар, блокировки,
              совпадения, переписки, жалобы и группы, созданные этим аккаунтом.
              Сообщения и созданные группы могут исчезнуть из истории других участников.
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
        <div
          className="fixed inset-0 z-[120] flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm"
          onClick={() => !deleting && setDeleteDialogOpen(false)}
        >
          <form
            onSubmit={handleDeleteAccount}
            onClick={(event) => event.stopPropagation()}
            className="mobile-dialog w-full max-w-md rounded-3xl border border-rose-500/25 bg-ink-900 p-6 shadow-2xl"
          >
            <div className="flex items-start gap-3">
              <ShieldAlert className="mt-0.5 h-6 w-6 shrink-0 text-rose-300" />
              <div>
                <h2 className="font-display text-xl font-bold">Подтверди удаление</h2>
                <p className="mt-1 text-sm text-white/55">Аккаунт {user.email ?? ''} будет удалён без возможности восстановления.</p>
              </div>
            </div>

            <label className="mt-5 block">
              <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Текущий пароль</span>
              <input
                type="password"
                value={deletePassword}
                onChange={(event) => setDeletePassword(event.target.value)}
                autoComplete="current-password"
                required
                disabled={deleting}
                className="w-full rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none focus:border-rose-400/60 disabled:opacity-60"
                placeholder="Введи пароль аккаунта"
              />
            </label>

            <label className="mt-4 block">
              <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Напиши DELETE для подтверждения</span>
              <input
                value={deleteConfirmation}
                onChange={(event) => setDeleteConfirmation(event.target.value)}
                autoComplete="off"
                required
                disabled={deleting}
                className="w-full rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none focus:border-rose-400/60 disabled:opacity-60"
                placeholder="DELETE"
              />
            </label>

            {deleteError && (
              <p role="alert" className="mt-4 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
                {deleteError}
              </p>
            )}

            <div className="mt-6 flex gap-2">
              <button
                type="button"
                onClick={() => setDeleteDialogOpen(false)}
                disabled={deleting}
                className="flex-1 rounded-full border border-white/15 py-3 text-sm font-semibold text-white/75 disabled:opacity-50"
              >
                Отмена
              </button>
              <button
                type="submit"
                disabled={deleting || deleteConfirmation !== 'DELETE' || !deletePassword}
                className="inline-flex flex-1 items-center justify-center gap-2 rounded-full bg-rose-600 py-3 text-sm font-semibold text-white disabled:cursor-not-allowed disabled:opacity-50"
              >
                {deleting ? <Loader2 className="h-4 w-4 animate-spin" /> : <Trash2 className="h-4 w-4" />}
                Удалить навсегда
              </button>
            </div>
          </form>
        </div>
      )}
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
