import { useState } from 'react';
import { AlertCircle, Loader2, ShieldAlert, LogOut, RefreshCw, Send } from 'lucide-react';
import type { AccountRestriction } from '@/lib/accountSafety';
import { createAccountEnforcementAppeal } from '@/lib/accountSafety';

type Props = {
  restriction: AccountRestriction;
  onRefresh: () => Promise<void>;
  onSignOut: () => Promise<void>;
};

const statusLabel: Record<string, string> = {
  submitted: 'Отправлена',
  reviewing: 'На рассмотрении',
  accepted: 'Удовлетворена',
  rejected: 'Отклонена',
};

export default function AccountRestrictionScreen({ restriction, onRefresh, onSignOut }: Props) {
  const [statement, setStatement] = useState('');
  const [sending, setSending] = useState(false);
  const [refreshing, setRefreshing] = useState(false);
  const [signingOut, setSigningOut] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState(false);
  const appeal = restriction.appeal;

  const submit = async (event: React.FormEvent) => {
    event.preventDefault();
    if (sending || appeal || sent) return;
    setSending(true);
    setError(null);
    try {
      await createAccountEnforcementAppeal(restriction.enforcement_id, statement);
      setSent(true);
    } catch {
      // Do not expose raw PostgREST/Postgres errors to a restricted user.
      setError('Не удалось отправить апелляцию. Проверь подключение и повтори попытку.');
    } finally {
      setSending(false);
    }
  };

  const refresh = async () => {
    setRefreshing(true);
    setError(null);
    try {
      await onRefresh();
    } catch {
      setError('Не удалось проверить восстановление доступа. Повтори попытку позже.');
    } finally {
      setRefreshing(false);
    }
  };

  const handleSignOut = async () => {
    if (signingOut) return;
    setSigningOut(true);
    setError(null);
    try {
      await onSignOut();
    } catch {
      setError('Не удалось завершить сеанс. Повтори попытку.');
    } finally {
      setSigningOut(false);
    }
  };

  return (
    <main className="flex min-h-screen items-center justify-center bg-ink-950 px-5 py-10 text-white">
      <section className="w-full max-w-xl rounded-3xl border border-amber-400/20 bg-ink-900 p-6 shadow-2xl sm:p-8">
        <div className="flex items-start gap-3">
          <div className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-amber-400/10 text-amber-200">
            <ShieldAlert className="h-6 w-6" />
          </div>
          <div>
            <h1 className="font-display text-xl font-bold">Доступ к аккаунту ограничен</h1>
            <p className="mt-1 text-sm leading-6 text-white/55">
              Обычные функции аккаунта временно недоступны. Ниже указана причина и доступный порядок обжалования.
            </p>
          </div>
        </div>

        <div className="mt-6 rounded-2xl border border-white/10 bg-white/[0.03] p-4">
          <p className="text-xs font-semibold uppercase tracking-wide text-white/45">Тип ограничения</p>
          <p className="mt-1 font-semibold">{restriction.enforcement_type === 'ban' ? 'Блокировка аккаунта' : 'Временное ограничение'}</p>
          <p className="mt-3 text-sm leading-6 text-white/70">{restriction.public_message}</p>
          {restriction.ends_at && (
            <p className="mt-3 text-xs text-white/45">
              Окончание: {new Date(restriction.ends_at).toLocaleString('ru-RU')}
            </p>
          )}
        </div>

        {appeal || sent ? (
          <div className="mt-5 rounded-2xl border border-white/10 bg-white/[0.03] p-4">
            <p className="text-sm font-semibold">Апелляция {sent && !appeal ? 'отправлена' : statusLabel[appeal?.status ?? 'submitted']}</p>
            <p className="mt-2 whitespace-pre-wrap text-sm text-white/60">{appeal?.statement ?? statement}</p>
            {appeal?.decision_note && (
              <p className="mt-3 rounded-xl bg-white/[0.04] p-3 text-sm text-white/70">
                Ответ: {appeal.decision_note}
              </p>
            )}
            {appeal?.status === 'accepted' && (
              <button
                type="button"
                onClick={() => void refresh()}
                disabled={refreshing}
                className="mt-4 inline-flex items-center gap-2 rounded-full bg-spark-500 px-4 py-2.5 text-sm font-semibold disabled:opacity-50"
              >
                {refreshing ? <Loader2 className="h-4 w-4 animate-spin" /> : <RefreshCw className="h-4 w-4" />}
                Проверить восстановление доступа
              </button>
            )}
          </div>
        ) : (
          <form onSubmit={submit} className="mt-5">
            <label className="block">
              <span className="text-sm font-semibold">Подать апелляцию</span>
              <span className="mt-1 block text-xs leading-5 text-white/45">
                Спокойно объясни, почему решение следует пересмотреть. Не указывай пароли, телефоны, ссылки или другие личные данные.
              </span>
              <textarea
                value={statement}
                onChange={(event) => setStatement(event.target.value)}
                minLength={30}
                maxLength={2000}
                rows={5}
                required
                disabled={sending}
                className="mt-3 w-full rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none focus:border-spark-500/60 disabled:opacity-60"
                placeholder="Опиши ситуацию и поясни, почему просишь пересмотреть ограничение."
              />
            </label>
            <p className="mt-1 text-right text-xs text-white/35">{statement.length}/2000</p>
            {error && (
              <p role="alert" className="mt-3 flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3 py-2.5 text-sm text-rose-200">
                <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" /> {error}
              </p>
            )}
            <button
              type="submit"
              disabled={sending || statement.trim().length < 30}
              className="mt-4 inline-flex w-full items-center justify-center gap-2 rounded-full bg-spark-500 px-5 py-3 text-sm font-semibold text-white disabled:cursor-not-allowed disabled:opacity-50"
            >
              {sending ? <Loader2 className="h-4 w-4 animate-spin" /> : <Send className="h-4 w-4" />}
              Отправить апелляцию
            </button>
          </form>
        )}

        {!error && (appeal?.status === 'rejected') && (
          <p className="mt-4 text-xs leading-5 text-white/40">
            Повторная апелляция по этому решению не предусмотрена. При наличии новых существенных обстоятельств используй контакт поддержки, опубликованный оператором сервиса.
          </p>
        )}
        {error && (appeal || sent) && (
          <p role="alert" className="mt-3 text-sm text-rose-200">{error}</p>
        )}

        <button
          type="button"
          onClick={() => void handleSignOut()}
          disabled={signingOut}
          className="mt-6 inline-flex items-center gap-2 text-sm text-white/50 hover:text-white disabled:cursor-not-allowed disabled:opacity-50"
        >
          <LogOut className="h-4 w-4" /> Выйти из аккаунта
        </button>
      </section>
    </main>
  );
}
