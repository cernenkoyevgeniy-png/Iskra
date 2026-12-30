import { useCallback, useEffect, useState } from 'react';
import { AlertCircle, Check, Clock3, Loader2, RefreshCw, Search, ShieldAlert, ShieldCheck, Siren, Trash2 } from 'lucide-react';
import { supabase } from '@/lib/supabase';

type AccountRow = {
  user_id: string;
  nickname: string;
  restriction_type: 'suspension' | 'ban' | null;
  restriction_ends_at: string | null;
};

type AppealRow = {
  appeal_id: string;
  enforcement_id: string;
  applicant_id: string | null;
  applicant_nickname: string | null;
  enforcement_type: 'suspension' | 'ban';
  public_message: string;
  original_moderator_id: string | null;
  statement: string;
  appeal_status: string;
  decision_note: string | null;
  created_at: string;
};

type SafetyFlagRow = {
  flag_id: string;
  message_type: 'direct' | 'group';
  message_id: string;
  group_id: string | null;
  author_id: string | null;
  author_nickname: string | null;
  message_body: string | null;
  category: string;
  severity: 'medium' | 'high';
  flag_status: string;
  created_at: string;
  review_note: string | null;
};

type ErrorSummaryRow = {
  category: string;
  component: string;
  error_name: string;
  event_count: number;
  last_seen: string;
};

type AlertSummary = {
  pending: number;
  processing: number;
  failed: number;
  delivered: number;
  dispatch_configured?: boolean;
};

type StaffRole = 'operator' | 'appeal_reviewer' | 'none' | 'conflict';

const reasonLabels: Record<string, string> = {
  harassment: 'Травля или преследование',
  threats: 'Угрозы',
  personal_data: 'Запрос или распространение личных данных',
  spam: 'Спам',
  safety: 'Риск безопасности',
  other: 'Другое',
};

const categoryLabels: Record<string, string> = {
  personal_data_request: 'Запрос личных данных',
  threat: 'Возможная угроза',
  personal_contact: 'Контактные данные',
  external_link: 'Внешняя ссылка',
  secrecy_pressure: 'Давление с требованием скрывать общение',
};

function errorText(error: unknown, fallback: string): string {
  // Keep raw database/provider messages out of moderator-facing screens.
  void error;
  return fallback;
}

export default function AccountSafetyPanel() {
  const [tab, setTab] = useState<'accounts' | 'appeals' | 'chat' | 'monitoring'>('accounts');
  const [staffRole, setStaffRole] = useState<StaffRole | null>(null);
  const [staffRoleLoading, setStaffRoleLoading] = useState(true);
  const [staffRoleCheckFailed, setStaffRoleCheckFailed] = useState(false);
  const [query, setQuery] = useState('');
  const [accounts, setAccounts] = useState<AccountRow[]>([]);
  const [selected, setSelected] = useState<AccountRow | null>(null);
  const [reason, setReason] = useState('safety');
  const [publicMessage, setPublicMessage] = useState('Аккаунт ограничен после проверки обращения о безопасности.');
  const [duration, setDuration] = useState('24');
  const [appeals, setAppeals] = useState<AppealRow[]>([]);
  const [flags, setFlags] = useState<SafetyFlagRow[]>([]);
  const [chatStatus, setChatStatus] = useState<'new' | 'reviewing'>('new');
  const [errors, setErrors] = useState<ErrorSummaryRow[]>([]);
  const [alertSummary, setAlertSummary] = useState<AlertSummary | null>(null);
  const [appealNotes, setAppealNotes] = useState<Record<string, string>>({});
  const [flagNotes, setFlagNotes] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    let inFlight = false;
    const refreshStaffRole = async () => {
      if (!active || inFlight) return;
      inFlight = true;
      try {
        const { data, error: roleError } = await supabase.rpc('get_my_safety_role');
        if (roleError) throw roleError;
        if (!active) return;
        const role = data as StaffRole;
        setStaffRole(role === 'operator' || role === 'appeal_reviewer' || role === 'conflict' ? role : 'none');
        setStaffRoleCheckFailed(false);
        setError(null);
      } catch {
        if (!active) return;
        setStaffRoleCheckFailed(true);
        setStaffRole('none');
        setError('Не удалось подтвердить полномочия сотрудника безопасности.');
      } finally {
        inFlight = false;
        if (active) setStaffRoleLoading(false);
      }
    };

    void refreshStaffRole();
    const timer = window.setInterval(() => {
      if (document.visibilityState !== 'hidden') void refreshStaffRole();
    }, 15000);
    window.addEventListener('focus', refreshStaffRole);
    return () => {
      active = false;
      window.clearInterval(timer);
      window.removeEventListener('focus', refreshStaffRole);
    };
  }, []);

  useEffect(() => {
    if (staffRole === 'appeal_reviewer') setTab('appeals');
    else if (staffRole === 'operator' && tab === 'appeals') setTab('accounts');
  }, [staffRole, tab]);

  useEffect(() => {
    if (staffRole === 'operator') {
      setAppeals([]);
      return;
    }
    setAccounts([]);
    setSelected(null);
    setFlags([]);
    setErrors([]);
    setAlertSummary(null);
  }, [staffRole]);

  const loadAppeals = useCallback(async () => {
    const { data, error: rpcError } = await supabase.rpc('list_account_enforcement_appeals');
    if (rpcError) throw rpcError;
    setAppeals((data ?? []) as AppealRow[]);
  }, []);

  const loadFlags = useCallback(async () => {
    const { data, error: rpcError } = await supabase.rpc('list_chat_safety_flags', { p_status: chatStatus });
    if (rpcError) throw rpcError;
    setFlags((data ?? []) as SafetyFlagRow[]);
  }, [chatStatus]);

  const loadMonitoring = useCallback(async () => {
    const [errorResult, alertResult] = await Promise.all([
      supabase.rpc('list_client_error_summary'),
      supabase.rpc('list_moderation_alert_summary'),
    ]);
    if (errorResult.error) throw errorResult.error;
    if (alertResult.error) throw alertResult.error;
    setErrors((errorResult.data ?? []) as ErrorSummaryRow[]);
    setAlertSummary(alertResult.data as AlertSummary);
  }, []);

  const refreshActiveTab = async () => {
    if (staffRoleLoading || staffRole === 'none' || staffRole === 'conflict' || staffRole === null) return;
    if (staffRole === 'operator' && tab === 'appeals') return;
    if (staffRole === 'appeal_reviewer' && tab !== 'appeals') return;
    setLoading(true);
    setError(null);
    try {
      if (tab === 'appeals') await loadAppeals();
      else if (tab === 'chat') await loadFlags();
      else if (tab === 'monitoring') await loadMonitoring();
    } catch (cause) {
      setError(errorText(cause, 'Не удалось обновить данные безопасности.'));
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (staffRoleLoading || staffRole === null || staffRole === 'none' || staffRole === 'conflict') return;
    if (staffRole === 'operator' && tab === 'appeals') return;
    if (staffRole === 'appeal_reviewer' && tab !== 'appeals') return;
    let active = true;
    setLoading(true);
    setError(null);
    const loaders = tab === 'appeals'
      ? [loadAppeals]
      : tab === 'chat'
        ? [loadFlags]
        : tab === 'monitoring'
          ? [loadMonitoring]
          : [];
    void Promise.all(loaders.map((load) => load()))
      .catch((cause) => { if (active) setError(errorText(cause, 'Не удалось загрузить данные безопасности.')); })
      .finally(() => { if (active) setLoading(false); });
    return () => { active = false; };
  }, [tab, loadAppeals, loadFlags, loadMonitoring, staffRole, staffRoleLoading]);

  const search = async (event: React.FormEvent) => {
    event.preventDefault();
    setError(null);
    setLoading(true);
    setSelected(null);
    try {
      const { data, error: rpcError } = await supabase.rpc('search_moderation_accounts', { p_query: query.trim() });
      if (rpcError) throw rpcError;
      setAccounts((data ?? []) as AccountRow[]);
    } catch (cause) {
      setError(errorText(cause, 'Не удалось выполнить поиск.'));
      setAccounts([]);
    } finally {
      setLoading(false);
    }
  };

  const enforce = async (type: 'suspension' | 'ban') => {
    if (!selected || saving) return;
    const label = type === 'ban' ? 'постоянную блокировку' : 'временное ограничение';
    if (!window.confirm(`Подтвердить ${label} для аккаунта @${selected.nickname}?`)) return;
    setSaving(selected.user_id);
    setError(null);
    try {
      const { error: rpcError } = await supabase.rpc('apply_account_enforcement', {
        p_target_user_id: selected.user_id,
        p_enforcement_type: type,
        p_duration_hours: type === 'suspension' ? Number(duration) : null,
        p_reason_code: reason,
        p_public_message: publicMessage.trim(),
      });
      if (rpcError) throw rpcError;
      setAccounts((rows) => rows.map((row) => row.user_id === selected.user_id
        ? { ...row, restriction_type: type, restriction_ends_at: type === 'suspension' ? new Date(Date.now() + Number(duration) * 3600000).toISOString() : null }
        : row));
      setSelected(null);
    } catch (cause) {
      setError(errorText(cause, 'Не удалось применить ограничение.'));
    } finally {
      setSaving(null);
    }
  };

  const decideAppeal = async (appeal: AppealRow, decision: 'accepted' | 'rejected') => {
    const note = (appealNotes[appeal.appeal_id] ?? '').trim();
    if (note.length < 5) {
      setError('Для решения апелляции добавь обоснование длиной не менее пяти символов.');
      return;
    }
    setSaving(appeal.appeal_id);
    setError(null);
    try {
      const { error: rpcError } = await supabase.rpc('review_account_enforcement_appeal', {
        p_appeal_id: appeal.appeal_id,
        p_decision: decision,
        p_note: note,
      });
      if (rpcError) throw rpcError;
      await loadAppeals();
    } catch (cause) {
      setError(errorText(cause, 'Не удалось сохранить решение по апелляции.'));
    } finally {
      setSaving(null);
    }
  };

  const reviewFlag = async (flag: SafetyFlagRow, status: 'reviewing' | 'resolved' | 'ignored', remove = false) => {
    const note = (flagNotes[flag.flag_id] ?? '').trim();
    if (note.length < 5) {
      setError('Для обработки сигнала добавь краткое обоснование.');
      return;
    }
    if (remove && !window.confirm('Удалить исходное сообщение? Это действие необратимо.')) return;
    setSaving(flag.flag_id);
    setError(null);
    try {
      const { error: rpcError } = await supabase.rpc('review_chat_safety_flag', {
        p_flag_id: flag.flag_id,
        p_new_status: status,
        p_note: note,
        p_remove_message: remove,
      });
      if (rpcError) throw rpcError;
      await loadFlags();
    } catch (cause) {
      setError(errorText(cause, 'Не удалось обработать сигнал.'));
    } finally {
      setSaving(null);
    }
  };

  if (staffRoleLoading) {
    return (
      <section className="mt-6 rounded-3xl border border-white/10 bg-ink-900/50 p-5 sm:p-6">
        <div className="flex items-center gap-3 text-sm text-white/60"><Loader2 className="h-4 w-4 animate-spin" /> Проверяем полномочия сотрудника безопасности…</div>
      </section>
    );
  }

  if (staffRole !== 'operator' && staffRole !== 'appeal_reviewer') {
    return (
      <section className="mt-6 rounded-3xl border border-white/10 bg-ink-900/50 p-5 sm:p-6">
        <h2 className="font-display text-xl font-bold">Доступ к инструментам безопасности закрыт</h2>
        <p role={staffRoleCheckFailed ? 'alert' : 'status'} className="mt-2 text-sm leading-6 text-white/50">
          {staffRole === 'conflict'
            ? 'У аккаунта обнаружены несовместимые роли. Владелец базы должен исправить назначения.'
            : staffRoleCheckFailed
              ? 'Не удалось подтвердить полномочия на сервере. Доступ остаётся закрытым; проверка автоматически повторится при возвращении на вкладку и через 15 секунд.'
              : 'Для этого аккаунта не найдено действующее назначение взрослого сотрудника безопасности.'}
        </p>
      </section>
    );
  }

  return (
    <section className="mt-6 rounded-3xl border border-white/10 bg-ink-900/50 p-5 sm:p-6">
      <div className="flex items-start gap-3">
        <ShieldCheck className="mt-0.5 h-6 w-6 shrink-0 text-spark-300" />
        <div>
          <h2 className="font-display text-xl font-bold">Безопасность аккаунтов и чатов</h2>
          <p className="mt-1 text-sm leading-6 text-white/50">
            {staffRole === 'operator'
              ? 'Роль: оператор безопасности. Доступны жалобы, сигналы и ограничения аккаунтов.'
              : 'Роль: независимый рецензент. Доступны только апелляции; исходный оператор не может рассмотреть собственное решение.'}
          </p>
        </div>
        <button type="button" onClick={() => void refreshActiveTab()} disabled={loading || tab === 'accounts'} className="ml-auto inline-flex items-center gap-2 rounded-full border border-white/15 px-3 py-2 text-xs text-white/70 disabled:opacity-40">
          <RefreshCw className="h-3.5 w-3.5" /> Обновить
        </button>
      </div>

      <div className="mt-5 flex flex-wrap gap-2" role="tablist" aria-label="Инструменты безопасности">
        {(staffRole === 'operator'
          ? ([['accounts', 'Аккаунты'], ['chat', 'Сигналы чатов'], ['monitoring', 'Мониторинг']] as const)
          : ([['appeals', 'Апелляции']] as const)).map(([key, label]) => (
          <button
            key={key}
            type="button"
            role="tab"
            aria-selected={tab === key}
            onClick={() => setTab(key)}
            className={`rounded-full border px-3.5 py-2 text-sm ${tab === key ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
          >
            {label}
          </button>
        ))}
      </div>

      {error && (
        <p role="alert" className="mt-4 flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
          <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" /> {error}
        </p>
      )}

      {tab === 'accounts' && (
        <div className="mt-5">
          <p className="text-sm text-white/55">Найди аккаунт по никнейму. Поиск показывает только минимум сведений, необходимых для проверки.</p>
          <form onSubmit={search} className="mt-3 flex flex-col gap-2 sm:flex-row">
            <input
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              minLength={2}
              maxLength={40}
              required
              placeholder="Никнейм пользователя"
              className="min-w-0 flex-1 rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none focus:border-spark-500/60"
            />
            <button type="submit" disabled={loading || query.trim().length < 2} className="inline-flex items-center justify-center gap-2 rounded-xl bg-spark-500 px-4 py-3 text-sm font-semibold text-white disabled:opacity-50">
              {loading ? <Loader2 className="h-4 w-4 animate-spin" /> : <Search className="h-4 w-4" />} Найти
            </button>
          </form>
          <div className="mt-4 space-y-2">
            {accounts.map((account) => (
              <button
                type="button"
                key={account.user_id}
                onClick={() => setSelected(account)}
                className={`flex w-full items-center gap-3 rounded-xl border px-3.5 py-3 text-left ${selected?.user_id === account.user_id ? 'border-spark-400/60 bg-spark-500/10' : 'border-white/10 bg-white/[0.02]'}`}
              >
                <div className="min-w-0 flex-1">
                  <p className="truncate text-sm font-semibold text-white">@{account.nickname}</p>
                  <p className="mt-0.5 text-xs text-white/40">
                    {account.restriction_type
                      ? account.restriction_type === 'ban' ? 'Блокировка активна' : `Ограничен до ${account.restriction_ends_at ? new Date(account.restriction_ends_at).toLocaleString('ru-RU') : '—'}`
                      : 'Активного ограничения нет'}
                  </p>
                </div>
                {account.restriction_type && <ShieldAlert className="h-4 w-4 text-amber-300" />}
              </button>
            ))}
            {!loading && query.trim().length >= 2 && accounts.length === 0 && (
              <p className="py-4 text-center text-sm text-white/40">Совпадений не найдено.</p>
            )}
          </div>
          {selected && (
            <div className="mt-4 rounded-2xl border border-white/10 bg-ink-950/70 p-4">
              <p className="font-semibold">@{selected.nickname}</p>
              <p className="mt-1 break-all font-mono text-[10px] text-white/30">{selected.user_id}</p>
              <label className="mt-4 block text-xs text-white/55">
                Причина
                <select value={reason} onChange={(event) => setReason(event.target.value)} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-900 px-3 py-2.5 text-sm text-white">
                  {Object.entries(reasonLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
                </select>
              </label>
              <label className="mt-3 block text-xs text-white/55">
                Сообщение пользователю
                <textarea value={publicMessage} onChange={(event) => setPublicMessage(event.target.value)} maxLength={240} rows={2} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-900 px-3 py-2.5 text-sm text-white" />
              </label>
              <label className="mt-3 block text-xs text-white/55">
                Срок временного ограничения
                <select value={duration} onChange={(event) => setDuration(event.target.value)} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-900 px-3 py-2.5 text-sm text-white">
                  <option value="24">24 часа</option>
                  <option value="72">3 дня</option>
                  <option value="168">7 дней</option>
                  <option value="720">30 дней</option>
                </select>
              </label>
              <div className="mt-4 flex flex-wrap gap-2">
                <button type="button" disabled={!!saving || !publicMessage.trim()} onClick={() => void enforce('suspension')} className="inline-flex items-center gap-2 rounded-full bg-amber-500/15 px-4 py-2.5 text-sm font-semibold text-amber-100 disabled:opacity-50">
                  {saving === selected.user_id ? <Loader2 className="h-4 w-4 animate-spin" /> : <Clock3 className="h-4 w-4" />} Ограничить временно
                </button>
                <button type="button" disabled={!!saving || !publicMessage.trim()} onClick={() => void enforce('ban')} className="inline-flex items-center gap-2 rounded-full border border-rose-400/30 px-4 py-2.5 text-sm font-semibold text-rose-200 disabled:opacity-50">
                  <ShieldAlert className="h-4 w-4" /> Заблокировать
                </button>
              </div>
              <p className="mt-3 text-xs leading-5 text-white/35">
                Применение ограничения блокирует обычные серверные действия аккаунта. Решение сохраняется в закрытом журнале.
              </p>
            </div>
          )}
        </div>
      )}

      {tab === 'appeals' && (
        <div className="mt-5">
          <p className="text-xs leading-5 text-white/45">
            Апелляцию должен рассматривать отдельно назначенный взрослый рецензент, который не принимал исходное решение. Без второго уполномоченного рецензента одобрение заблокировано.
          </p>
          {loading && <div className="flex justify-center py-8"><Loader2 className="h-5 w-5 animate-spin text-white/50" /></div>}
          {!loading && appeals.length === 0 && !error && <p className="py-8 text-center text-sm text-white/40">Открытых апелляций нет.</p>}
          <div className="mt-4 space-y-3">
            {appeals.map((appeal) => (
              <article key={appeal.appeal_id} className="rounded-2xl border border-white/10 bg-white/[0.02] p-4">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="font-semibold">{appeal.applicant_nickname ? `@${appeal.applicant_nickname}` : 'Аккаунт удалён'}</p>
                  <span className="rounded-full bg-amber-400/10 px-2.5 py-1 text-xs text-amber-100">{appeal.enforcement_type === 'ban' ? 'Блокировка' : 'Временное ограничение'}</span>
                </div>
                <p className="mt-3 whitespace-pre-wrap text-sm leading-6 text-white/70">{appeal.statement}</p>
                <label className="mt-3 block text-xs text-white/55">
                  Обоснование решения
                  <textarea rows={2} maxLength={500} value={appealNotes[appeal.appeal_id] ?? ''} onChange={(event) => setAppealNotes((prev) => ({ ...prev, [appeal.appeal_id]: event.target.value }))} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2.5 text-sm text-white" />
                </label>
                <div className="mt-3 flex flex-wrap gap-2">
                  <button type="button" disabled={!!saving} onClick={() => void decideAppeal(appeal, 'accepted')} className="inline-flex items-center gap-1.5 rounded-full bg-emerald-500/15 px-3.5 py-2 text-xs font-semibold text-emerald-100 disabled:opacity-50">
                    <Check className="h-3.5 w-3.5" /> Удовлетворить и снять ограничение
                  </button>
                  <button type="button" disabled={!!saving} onClick={() => void decideAppeal(appeal, 'rejected')} className="rounded-full border border-white/15 px-3.5 py-2 text-xs font-semibold text-white/70 disabled:opacity-50">
                    Отклонить
                  </button>
                </div>
              </article>
            ))}
          </div>
        </div>
      )}

      {tab === 'chat' && (
        <div className="mt-5">
          <p className="text-xs leading-5 text-white/45">
            Правила проверяют признаки запроса личных данных, угроз, давления с требованием скрывать общение и обмена контактами/ссылками. Это только подсказки для проверки: автоматических наказаний нет.
          </p>
          <label className="mt-3 block max-w-xs text-xs text-white/55">
            Очередь
            <select value={chatStatus} onChange={(event) => setChatStatus(event.target.value as 'new' | 'reviewing')} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2.5 text-sm text-white">
              <option value="new">Новые сигналы</option>
              <option value="reviewing">На проверке</option>
            </select>
          </label>
          {loading && <div className="flex justify-center py-8"><Loader2 className="h-5 w-5 animate-spin text-white/50" /></div>}
          {!loading && flags.length === 0 && !error && <p className="py-8 text-center text-sm text-white/40">Новых сигналов нет.</p>}
          <div className="mt-4 space-y-3">
            {flags.map((flag) => (
              <article key={flag.flag_id} className="rounded-2xl border border-white/10 bg-white/[0.02] p-4">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="text-sm font-semibold">{categoryLabels[flag.category] ?? flag.category}</p>
                  <span className={`rounded-full px-2.5 py-1 text-xs ${flag.severity === 'high' ? 'bg-rose-500/15 text-rose-200' : 'bg-amber-400/10 text-amber-100'}`}>{flag.severity === 'high' ? 'Высокий приоритет' : 'Проверить'}</span>
                </div>
                <p className="mt-2 text-xs text-white/40">{flag.message_type === 'direct' ? 'Личное сообщение' : 'Сообщение сообщества'} · @{flag.author_nickname ?? 'пользователь'} · {new Date(flag.created_at).toLocaleString('ru-RU')}</p>
                <blockquote className="mt-3 rounded-xl border-l-2 border-white/15 bg-ink-950 p-3 text-sm leading-6 text-white/70">
                  {flag.message_body ?? 'Исходное сообщение уже недоступно.'}
                </blockquote>
                <label className="mt-3 block text-xs text-white/55">
                  Заметка модератора
                  <textarea rows={2} maxLength={500} value={flagNotes[flag.flag_id] ?? ''} onChange={(event) => setFlagNotes((prev) => ({ ...prev, [flag.flag_id]: event.target.value }))} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2.5 text-sm text-white" />
                </label>
                <div className="mt-3 flex flex-wrap gap-2">
                  <button type="button" disabled={!!saving} onClick={() => void reviewFlag(flag, 'reviewing')} className="rounded-full border border-white/15 px-3.5 py-2 text-xs font-semibold text-white/70 disabled:opacity-50">На проверку</button>
                  <button type="button" disabled={!!saving} onClick={() => void reviewFlag(flag, 'ignored')} className="rounded-full border border-white/15 px-3.5 py-2 text-xs font-semibold text-white/70 disabled:opacity-50">Ложное срабатывание</button>
                  <button type="button" disabled={!!saving} onClick={() => void reviewFlag(flag, 'resolved')} className="inline-flex items-center gap-1.5 rounded-full bg-emerald-500/15 px-3.5 py-2 text-xs font-semibold text-emerald-100 disabled:opacity-50"><Check className="h-3.5 w-3.5" /> Закрыть без удаления</button>
                  <button type="button" disabled={!!saving} onClick={() => void reviewFlag(flag, 'resolved', true)} className="inline-flex items-center gap-1.5 rounded-full border border-rose-400/25 px-3.5 py-2 text-xs font-semibold text-rose-200 disabled:opacity-50"><Trash2 className="h-3.5 w-3.5" /> Удалить сообщение</button>
                </div>
              </article>
            ))}
          </div>
        </div>
      )}

      {tab === 'monitoring' && (
        <div className="mt-5 space-y-5">
          <div className="rounded-2xl border border-white/10 bg-white/[0.02] p-4">
            <div className="flex items-center gap-2"><Siren className="h-4 w-4 text-amber-200" /><h3 className="font-semibold">Внешние экстренные уведомления</h3></div>
            {alertSummary ? (
              <>
                <div className="mt-3 grid grid-cols-2 gap-2 sm:grid-cols-4">
                  {([['Ожидают', alertSummary.pending], ['В обработке', alertSummary.processing], ['Ошибки', alertSummary.failed], ['Доставлены', alertSummary.delivered]] as const).map(([label, value]) => (
                    <div key={label} className="rounded-xl bg-white/[0.04] p-3">
                      <p className="text-xs text-white/45">{label}</p><p className="mt-1 text-xl font-bold tabular-nums">{value}</p>
                    </div>
                  ))}
                </div>
                <p className="mt-3 text-xs leading-5 text-white/40">
                  Очередь работает внутри БД. Отправка наружу не включится, пока владелец проекта не задаст webhook и секрет, а также расписание вызова Edge Function.
                </p>
              </>
            ) : <p className="mt-2 text-sm text-white/45">Сводка недоступна.</p>}
          </div>
          <div>
            <div className="flex items-center gap-2"><AlertCircle className="h-4 w-4 text-spark-300" /><h3 className="font-semibold">Ошибки приложения · последние 24 часа</h3></div>
            {errors.length === 0 ? (
              <p className="mt-3 text-sm text-white/45">Событий нет или сводка ещё недоступна.</p>
            ) : (
              <div className="mt-3 space-y-2">
                {errors.map((item, index) => (
                  <div key={`${item.category}-${item.component}-${item.error_name}-${index}`} className="flex items-center gap-3 rounded-xl border border-white/10 bg-white/[0.02] px-3.5 py-3">
                    <div className="min-w-0 flex-1">
                      <p className="truncate text-sm font-semibold">{item.error_name}</p>
                      <p className="mt-0.5 text-xs text-white/40">{item.category} · {item.component} · {new Date(item.last_seen).toLocaleString('ru-RU')}</p>
                    </div>
                    <span className="rounded-full bg-white/10 px-2.5 py-1 text-xs font-semibold tabular-nums">{item.event_count}</span>
                  </div>
                ))}
              </div>
            )}
          </div>
          <p className="text-xs leading-5 text-white/35">
            Телеметрия не сохраняет тексты исключений, stack trace, URL, токены или содержимое запросов. Это базовая внутренняя сводка, а не замена внешнему APM/Sentry с on-call.
          </p>
        </div>
      )}
    </section>
  );
}
