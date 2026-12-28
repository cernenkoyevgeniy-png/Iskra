import { safeErrorMessage } from '@/lib/safeErrorMessage';
import { useState, type FormEvent, type ReactNode } from 'react';
import { supabase, supabaseConfigured } from '@/lib/supabase';
import SparkMark from '@/components/SparkMark';
import { AlertCircle, ArrowRight, Loader2, Lock, Mail } from 'lucide-react';

export default function AuthScreen() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (loading) return;

    if (!supabaseConfigured) {
      setError('Сервер авторизации не подключён. Вход временно недоступен.');
      return;
    }

    setLoading(true);
    setError(null);
    try {
      const { error: signInError } = await supabase.auth.signInWithPassword({
        email: email.trim(),
        password,
      });

      if (signInError) {
        const message = signInError.message.toLowerCase();
        if (message.includes('not confirmed')) {
          throw new Error('Этот тестовый аккаунт ещё не подтверждён. Создай новый только после того, как регистрация будет открыта.');
        }
        if (message.includes('invalid login credentials')) {
          throw new Error('Неверный email или пароль.');
        }
        throw signInError;
      }
    } catch (cause) {
      setError(safeErrorMessage(cause, 'Не удалось войти. Попробуй ещё раз.'));
    } finally {
      setLoading(false);
    }
  };

  return (
    <main className="iskra-auth relative flex min-h-screen items-center justify-center overflow-hidden bg-ink-950 px-5 py-10 text-white">
      <div className="pointer-events-none absolute inset-0 -z-10 bg-radial-spark" />
      <div className="pointer-events-none absolute inset-0 -z-10 bg-grid [mask-image:radial-gradient(70%_60%_at_50%_30%,black,transparent)]" />
      <section className="w-full max-w-md">
        <div className="mb-7 text-center">
          <SparkMark className="mx-auto h-14 w-14" animate />
          <h1 className="mt-4 font-display text-2xl font-extrabold tracking-tight">ISKRA <span className="text-spark-500">SPORT</span></h1>
          <p className="mt-1 text-sm text-white/55">Найди свою команду. Найди своих людей.</p>
        </div>

        <div className="iskra-auth-card glass rounded-3xl p-6 shadow-2xl sm:p-7">
          <h2 className="font-display text-xl font-bold">Войти</h2>
          {!supabaseConfigured && (
            <div role="alert" className="mt-4 flex items-start gap-2 rounded-xl border border-amber-400/30 bg-amber-400/10 px-3.5 py-3 text-sm text-amber-100">
              <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
              <span>Подключение к серверу не настроено. Вход пока недоступен.</span>
            </div>
          )}

          <form onSubmit={handleSubmit} className="mt-6 space-y-4">
            <Field
              icon={<Mail className="h-4 w-4" />}
              label="Email"
              type="email"
              value={email}
              onChange={(value) => { setEmail(value); setError(null); }}
              placeholder="you@example.com"
              autoComplete="email"
            />
            <Field
              icon={<Lock className="h-4 w-4" />}
              label="Пароль"
              type="password"
              value={password}
              onChange={(value) => { setPassword(value); setError(null); }}
              placeholder="Твой пароль"
              autoComplete="current-password"
            />

            {error && (
              <div role="alert" className="flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
                <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
                <span>{error}</span>
              </div>
            )}

            <button
              type="submit"
              disabled={loading || !supabaseConfigured || !email.trim() || !password}
              className="group relative inline-flex w-full items-center justify-center gap-2 overflow-hidden rounded-full bg-spark-500 px-6 py-3.5 text-base font-semibold text-white shadow-xl shadow-spark-500/30 transition-transform duration-300 hover:scale-[1.02] disabled:cursor-not-allowed disabled:opacity-60"
            >
              <span className="absolute inset-0 -translate-x-full bg-gradient-to-r from-transparent via-white/30 to-transparent transition-transform duration-700 group-hover:translate-x-full" />
              {loading ? <Loader2 className="h-5 w-5 animate-spin" /> : <>Войти <ArrowRight className="h-4 w-4" /></>}
            </button>
          </form>

          <div className="mt-5 space-y-2 text-center">
            <p className="text-xs leading-5 text-white/45">
              Новая регистрация временно закрыта. Черновики юридических документов не показываются и не используются как согласие.
            </p>
            <p className="text-xs leading-5 text-white/35">
              Восстановление пароля будет включено после настройки надёжной отправки писем.
            </p>
          </div>
        </div>
      </section>
    </main>
  );
}

function Field({
  label,
  value,
  onChange,
  type = 'text',
  placeholder,
  icon,
  autoComplete,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  type?: string;
  placeholder?: string;
  icon: ReactNode;
  autoComplete?: string;
}) {
  return (
    <label className="block">
      <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">
        {label}
      </span>
      <span className="relative block">
        <span className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-white/40">
          {icon}
        </span>
        <input
          type={type}
          value={value}
          onChange={(event) => onChange(event.target.value)}
          placeholder={placeholder}
          autoComplete={autoComplete}
          required
          className="w-full rounded-xl border border-white/10 bg-ink-900/60 py-3 pl-10 pr-3.5 text-base text-white placeholder-white/30 outline-none transition-colors focus:border-spark-500/60 focus:bg-ink-900/80"
        />
      </span>
    </label>
  );
}
