import { useState } from 'react';
import { supabase, supabaseConfigured } from '@/lib/supabase';
import SparkMark from '@/components/SparkMark';
import { Loader2, AlertCircle, Mail, Lock, User, ArrowRight, ArrowLeft, X } from 'lucide-react';

type Mode = 'signin' | 'signup' | 'reset' | 'verify';

const COMMUNITY_RULES_VERSION = '1.0';
const PERSONAL_DATA_CONSENT_VERSION = '1.0';
const PRIVACY_POLICY_VERSION = '0.1';

export default function AuthScreen() {
  const [mode, setMode] = useState<Mode>('signup');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [otp, setOtp] = useState('');
  const [nickname, setNickname] = useState('');
  const [acceptedRules, setAcceptedRules] = useState(false);
  const [acceptedPersonalDataConsent, setAcceptedPersonalDataConsent] = useState(false);
  const [acknowledgedPrivacyPolicy, setAcknowledgedPrivacyPolicy] = useState(false);
  const [showRules, setShowRules] = useState(false);
  const [showPrivacyPolicy, setShowPrivacyPolicy] = useState(false);
  const [showPersonalDataConsent, setShowPersonalDataConsent] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState<string | null>(null);
  const [resending, setResending] = useState(false);

  const reset = () => {
    setError(null);
    setInfo(null);
  };

  const handleResendConfirmation = async () => {
    if (!supabaseConfigured || !email.trim()) return;
    setError(null);
    setResending(true);
    try {
      const { error: resendError } = await supabase.auth.resend({
        type: 'signup',
        email: email.trim(),
        options: { emailRedirectTo: window.location.origin },
      });
      if (resendError) throw resendError;
      setInfo('Запрос на повторное письмо отправлен. Проверь входящие и папку «Спам».');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Не удалось повторно отправить письмо');
    } finally {
      setResending(false);
    }
  };

  const validateNickname = (nick: string) => {
    if (nick.length < 3) return 'Никнейм должен быть не короче 3 символов';
    if (nick.length > 24) return 'Никнейм должен быть не длиннее 24 символов';
    if (!/^[a-zA-Z0-9_а-яА-ЯёЁ.-]+$/.test(nick))
      return 'Допустимы буквы, цифры, _, . и -';
    return null;
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (mode === 'signup' && (!acceptedRules || !acceptedPersonalDataConsent || !acknowledgedPrivacyPolicy)) {
      setError('Для регистрации нужно отдельно принять Правила сообщества, ознакомиться с Политикой конфиденциальности и дать отдельное согласие на обработку персональных данных.');
      return;
    }
    if (!supabaseConfigured) {
      setError('Сервер авторизации не подключён. Для входа и регистрации нужно настроить Supabase в проекте Vercel.');
      return;
    }
    reset();
    setLoading(true);
    try {
      if (mode === 'verify') {
        if (!otp.trim()) throw new Error('Введи код из письма');
        const { error: verifyError } = await supabase.auth.verifyOtp({
          email: email.trim(),
          token: otp.trim(),
          // Signup confirmation OTPs must use the 'signup' type.
          // 'email' is for email OTP sign-in and rejects a signup confirmation token.
          type: 'signup',
        });
        if (verifyError) throw verifyError;
        setInfo('Email подтверждён. Аккаунт готов к использованию.');
        setOtp('');
        return;
      }

      if (mode === 'reset') {
        const { error: err } = await supabase.auth.resetPasswordForEmail(email.trim(), {
          redirectTo: window.location.origin,
        });
        if (err) throw err;
        setInfo('Ссылка для восстановления пароля отправлена на почту.');
        return;
      }

      if (mode === 'signup') {
        const normalizedNickname = nickname.trim();
        const nickErr = validateNickname(normalizedNickname);
        if (nickErr) throw new Error(nickErr);
        if (password.length < 8) throw new Error('Пароль должен быть не короче 8 символов');

        // Availability is enforced by the case-insensitive unique index on profiles.nickname.
        // Do not call a public SECURITY DEFINER availability RPC: it allows anonymous
        // users to enumerate registered nicknames.
        const { data, error: err } = await supabase.auth.signUp({
          email: email.trim(),
          password,
          options: {
            data: {
              nickname: normalizedNickname,
              accepted_community_rules_version: COMMUNITY_RULES_VERSION,
              accepted_personal_data_consent_version: PERSONAL_DATA_CONSENT_VERSION,
              accepted_privacy_policy_version: PRIVACY_POLICY_VERSION,
            },
            emailRedirectTo: window.location.origin,
          },
        });
        if (err) throw err;
        if (!data.user) throw new Error('Не удалось создать аккаунт');
        if (data.user.identities?.length === 0) {
          setInfo('Не удалось начать подтверждение для этого адреса. Попробуй войти или восстановить пароль.');
          setMode('signin');
          setAcceptedRules(false);
          setAcceptedPersonalDataConsent(false);
          setAcknowledgedPrivacyPolicy(false);
          return;
        }
        setInfo('Аккаунт создан. Введи код из письма, чтобы подтвердить email.');
        setOtp('');
        setMode('verify');
        return;
      }

      // signin
      const { error: err } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
      if (err) {
        if (err.message.toLowerCase().includes('not confirmed')) {
          throw new Error('Подтверди email по ссылке из письма перед входом.');
        }
        throw err;
      }
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Произошла ошибка';
      const errorCode =
        typeof err === 'object' && err !== null && 'code' in err
          ? String((err as { code?: unknown }).code ?? '')
          : '';
      // The database's unique index remains authoritative without exposing
      // nickname availability to anonymous clients.
      if (
        errorCode === '23505' ||
        /nickname|duplicate key|unique constraint|profiles_nickname_ci_idx/i.test(msg)
      ) {
        setError('Этот никнейм уже занят. Придумай другой.');
      } else if (mode === 'signup' && /database error saving new user/i.test(msg)) {
        setError('Не удалось создать профиль. Проверь никнейм и попробуй другой.');
      } else {
        setError(msg);
      }
    } finally {
      setLoading(false);
    }
  };

  const title = mode === 'signup' ? 'Создать профиль' : mode === 'signin' ? 'Войти' : mode === 'verify' ? 'Подтвердить email' : 'Восстановить пароль';
  const buttonLabel =
    mode === 'signup' ? 'Зарегистрироваться' : mode === 'signin' ? 'Войти' : mode === 'verify' ? 'Подтвердить код' : 'Отправить ссылку';

  return (
    <div className="relative min-h-screen overflow-hidden bg-ink-950">
      <div className="absolute inset-0 -z-10 bg-radial-spark" />
      <div className="absolute inset-0 -z-10 bg-grid [mask-image:radial-gradient(70%_60%_at_50%_30%,black,transparent)]" />
      <div className="absolute -left-24 top-32 -z-10 h-72 w-72 rounded-full bg-spark-500/20 blur-3xl animate-glow" />
      <div className="absolute right-0 top-20 -z-10 h-96 w-96 rounded-full bg-rose-500/15 blur-3xl animate-glow [animation-delay:1.5s]" />

      <div className="mx-auto flex min-h-screen max-w-md flex-col justify-center px-5 py-10 sm:px-6">
        <div className="mb-7 text-center">
          <div className="mx-auto flex h-14 w-14 items-center justify-center">
            <SparkMark className="h-12 w-12" animate />
          </div>
          <h1 className="mt-4 font-display text-2xl font-extrabold tracking-tight">Искра</h1>
          <p className="mt-1 text-sm text-white/55">Найди своих. Зажги общение.</p>
        </div>

        <div className="glass rounded-3xl p-7 shadow-2xl">
          <h2 className="font-display text-xl font-bold">{title}</h2>
          {mode === 'verify' && (
            <p className="mt-2 text-sm leading-6 text-white/55">
              Введи одноразовый код из письма. Если письмо не пришло, проверь адрес и запроси новый код ниже.
            </p>
          )}

          {!supabaseConfigured && (
            <div role="alert" className="mt-4 flex items-start gap-2 rounded-xl border border-amber-400/30 bg-amber-400/10 px-3.5 py-3 text-sm text-amber-100">
              <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
              <span>Предварительный просмотр: интерфейс доступен, но вход и регистрация пока отключены — сервер Supabase не подключён.</span>
            </div>
          )}

          <form onSubmit={handleSubmit} className="mt-6 space-y-4">
            {mode === 'signup' && (
              <Field
                icon={<User className="h-4 w-4" />}
                label="Никнейм"
                value={nickname}
                onChange={(v) => { setNickname(v); reset(); }}
                placeholder="например, миша"
                autoComplete="username"
              />
            )}
            <Field
              icon={<Mail className="h-4 w-4" />}
              label="Email"
              type="email"
              value={email}
              onChange={(v) => { setEmail(v); reset(); }}
              placeholder="you@example.com"
              autoComplete="email"
            />
            {mode === 'verify' && (
              <Field
                icon={<Mail className="h-4 w-4" />}
                label="Код из письма"
                value={otp}
                onChange={(v) => { setOtp(v.replace(/\s/g, '')); reset(); }}
                placeholder="Введи код из письма"
                autoComplete="one-time-code"
              />
            )}
            {mode === 'verify' && (
              <button
                type="button"
                onClick={() => void handleResendConfirmation()}
                disabled={resending || !email.trim() || !supabaseConfigured}
                className="text-sm font-semibold text-white/65 underline decoration-white/30 underline-offset-4 transition-colors hover:text-white disabled:cursor-not-allowed disabled:opacity-50"
              >
                {resending ? 'Отправляем новый код...' : 'Отправить новый код на почту'}
              </button>
            )}
            {mode !== 'reset' && mode !== 'verify' && (
              <Field
                icon={<Lock className="h-4 w-4" />}
                label="Пароль"
                type="password"
                value={password}
                onChange={(v) => { setPassword(v); reset(); }}
                placeholder="минимум 8 символов"
                autoComplete={mode === 'signup' ? 'new-password' : 'current-password'}
              />
            )}

            {mode === 'signup' && (
              <div className="rounded-xl border border-white/10 bg-white/[0.03] px-3.5 py-3">
                <div className="flex items-start gap-3">
                  <input
                    id="community-rules-consent"
                    type="checkbox"
                    checked={acceptedRules}
                    onChange={(e) => { setAcceptedRules(e.target.checked); reset(); }}
                    className="mt-1 h-4 w-4 shrink-0 accent-orange-500"
                    required
                  />
                  <label htmlFor="community-rules-consent" className="cursor-pointer text-sm leading-6 text-white/80">
                    Я прочитал(а) Правила сообщества Искры и согласен(на) их соблюдать.
                  </label>
                </div>
                <button
                  type="button"
                  onClick={() => setShowRules(true)}
                  className="ml-7 mt-2 text-xs font-semibold text-orange-300 underline decoration-orange-300/50 underline-offset-4 hover:text-orange-200"
                >
                  Открыть правила
                </button>
                <p className="mt-2 text-xs text-white/40">Без этой отметки регистрация невозможна.</p>
              </div>
            )}

            {mode === 'signup' && (
              <div className="rounded-xl border border-white/10 bg-white/[0.03] px-3.5 py-3">
                <div className="flex items-start gap-3">
                  <input
                    id="privacy-policy-acknowledgement"
                    type="checkbox"
                    checked={acknowledgedPrivacyPolicy}
                    onChange={(e) => { setAcknowledgedPrivacyPolicy(e.target.checked); reset(); }}
                    className="mt-1 h-4 w-4 shrink-0 accent-orange-500"
                    required
                  />
                  <label htmlFor="privacy-policy-acknowledgement" className="cursor-pointer text-sm leading-6 text-white/80">
                    Я ознакомился(ась) с Политикой конфиденциальности Искры.
                  </label>
                </div>
                <button
                  type="button"
                  onClick={() => setShowPrivacyPolicy(true)}
                  className="ml-7 mt-2 text-xs font-semibold text-orange-300 underline decoration-orange-300/50 underline-offset-4 hover:text-orange-200"
                >
                  Открыть политику · версия {PRIVACY_POLICY_VERSION}
                </button>
                <p className="mt-2 text-xs text-white/40">Это отдельное ознакомление с политикой, не согласие на обработку данных.</p>
              </div>
            )}

            {mode === 'signup' && (
              <div className="rounded-xl border border-white/10 bg-white/[0.03] px-3.5 py-3">
                <div className="flex items-start gap-3">
                  <input
                    id="personal-data-consent"
                    type="checkbox"
                    checked={acceptedPersonalDataConsent}
                    onChange={(e) => { setAcceptedPersonalDataConsent(e.target.checked); reset(); }}
                    className="mt-1 h-4 w-4 shrink-0 accent-orange-500"
                    required
                  />
                  <label htmlFor="personal-data-consent" className="cursor-pointer text-sm leading-6 text-white/80">
                    Я даю отдельное согласие на обработку персональных данных на условиях документа.
                  </label>
                </div>
                <button
                  type="button"
                  onClick={() => setShowPersonalDataConsent(true)}
                  className="ml-7 mt-2 text-xs font-semibold text-orange-300 underline decoration-orange-300/50 underline-offset-4 hover:text-orange-200"
                >
                  Открыть текст согласия · версия {PERSONAL_DATA_CONSENT_VERSION}
                </button>
                <p className="mt-2 text-xs text-white/40">Это отдельная отметка, не объединённая с правилами сообщества.</p>
              </div>
            )}

            {error && (
              <div className="flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
                <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
                <span>{error}</span>
              </div>
            )}
            {info && (
              <div className="rounded-xl border border-emerald-400/30 bg-emerald-400/10 px-3.5 py-2.5 text-sm text-emerald-200">
                <p>{info}</p>
              </div>
            )}

            <button
              type="submit"
              disabled={loading || !supabaseConfigured || (mode === 'signup' && (!acceptedRules || !acceptedPersonalDataConsent || !acknowledgedPrivacyPolicy))}
              className="group relative inline-flex w-full items-center justify-center gap-2 overflow-hidden rounded-full bg-gradient-to-r from-spark-500 via-rose-500 to-ember-500 px-6 py-3.5 text-base font-semibold text-white shadow-xl shadow-spark-500/30 transition-transform duration-300 hover:scale-[1.02] disabled:cursor-not-allowed disabled:opacity-70"
            >
              <span className="absolute inset-0 -translate-x-full bg-gradient-to-r from-transparent via-white/30 to-transparent transition-transform duration-700 group-hover:translate-x-full" />
              {loading ? <Loader2 className="h-5 w-5 animate-spin" /> : buttonLabel}
              {!loading && <ArrowRight className="h-4 w-4" />}
            </button>
          </form>

          <div className="mt-6 space-y-2 text-center text-sm">
            {mode === 'signin' && (
              <>
                <button
                  type="button"
                  onClick={() => { setMode('verify'); reset(); }}
                  className="block w-full text-white/65 transition-colors hover:text-white"
                >
                  Есть код из письма? Подтвердить email
                </button>
                <button
                  type="button"
                  onClick={() => { setMode('signup'); setAcceptedRules(false); setAcceptedPersonalDataConsent(false); setAcknowledgedPrivacyPolicy(false); reset(); }}
                  className="block w-full text-white/65 transition-colors hover:text-white"
                >
                  Нет аккаунта? Зарегистрироваться
                </button>
                <button
                  type="button"
                  onClick={() => { setMode('reset'); reset(); }}
                  className="block w-full text-white/45 transition-colors hover:text-white/70"
                >
                  Забыли пароль?
                </button>
              </>
            )}
            {mode === 'signup' && (
              <button
                type="button"
                onClick={() => { setMode('signin'); setAcceptedRules(false); setAcceptedPersonalDataConsent(false); setAcknowledgedPrivacyPolicy(false); reset(); }}
                className="inline-flex items-center gap-1.5 text-white/65 transition-colors hover:text-white"
              >
                <ArrowLeft className="h-3.5 w-3.5" /> Уже есть аккаунт? Войти
              </button>
            )}
            {(mode === 'verify' || mode === 'reset') && (
              <button
                type="button"
                onClick={() => { setMode('signin'); reset(); }}
                className="inline-flex items-center gap-1.5 text-white/65 transition-colors hover:text-white"
              >
                <ArrowLeft className="h-3.5 w-3.5" /> Вернуться ко входу
              </button>
            )}
          </div>
        </div>

        {showPrivacyPolicy && (
          <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm" role="presentation" onMouseDown={(e) => { if (e.target === e.currentTarget) setShowPrivacyPolicy(false); }}>
            <section role="dialog" aria-modal="true" aria-labelledby="privacy-policy-title" className="glass max-h-[85vh] w-full max-w-lg overflow-y-auto rounded-3xl p-6 shadow-2xl">
              <div className="flex items-start justify-between gap-4">
                <div>
                  <p className="text-xs font-semibold uppercase tracking-wider text-orange-300">Искра · версия {PRIVACY_POLICY_VERSION}</p>
                  <h2 id="privacy-policy-title" className="mt-2 font-display text-xl font-bold">Политика конфиденциальности</h2>
                </div>
                <button type="button" onClick={() => setShowPrivacyPolicy(false)} aria-label="Закрыть политику" className="rounded-full p-2 text-white/55 hover:bg-white/10 hover:text-white"><X className="h-5 w-5" /></button>
              </div>
              <div className="mt-5 space-y-4 text-sm leading-6 text-white/75">
                <p className="rounded-xl border border-amber-400/30 bg-amber-400/10 p-3 text-xs text-amber-100">ПРОЕКТ ДОКУМЕНТА. Оператор, адрес, контакт, правовые основания и сроки хранения ещё не утверждены. До юридической проверки эта версия не предназначена для публичного запуска.</p>
                <div><h3 className="font-semibold text-white">Какие данные могут обрабатываться</h3><p>Email и ID аккаунта, никнейм, аватар, описание, интересы, школа и класс (если указаны), настройки приватности, сообщения, сведения о группах и приглашениях, блокировки, Match, жалобы и технические журналы.</p></div>
                <div><h3 className="font-semibold text-white">Для чего</h3><p>Регистрация и вход, работа профилей и поиска, личные и групповые чаты, Match, обработка жалоб и блокировок, безопасность и диагностика.</p></div>
                <div><h3 className="font-semibold text-white">Кто оказывает инфраструктурные услуги</h3><p>В тестовой конфигурации используются Supabase (тестовый регион eu-west-1, Ирландия) и Vercel Preview. Resend пока не настроен как SMTP-поставщик. Полный список обработчиков и регионов должен быть подтверждён оператором.</p></div>
                <div><h3 className="font-semibold text-white">Хранение и права пользователя</h3><p>Сроки хранения аккаунтов, сообщений, жалоб, журналов и резервных копий должны быть утверждены. Пользователь должен иметь способ запросить доступ, исправление, ограничение или удаление данных и отозвать согласие в предусмотренных законом случаях.</p></div>
                <div><h3 className="font-semibold text-white">Несовершеннолетние и место хранения</h3><p>Возрастные правила, порядок согласия законного представителя и допустимая инфраструктура для школьников ещё требуют отдельного решения. Текущая тестовая база находится в Ирландии; её нельзя автоматически считать подходящей для production.</p></div>
                <p className="text-xs text-white/50">Полный рабочий текст: <a href="https://github.com/cernenkoyevgeniy-png/Iskra/blob/iskra/privacy-and-launch-readiness/docs/PRIVACY_POLICY_DRAFT.md" target="_blank" rel="noreferrer" className="font-semibold text-orange-300 underline underline-offset-4">открыть черновик политики</a>. Контакты оператора и окончательная редакция будут добавлены после утверждения.</p>
              </div>
              <button type="button" onClick={() => setShowPrivacyPolicy(false)} className="mt-6 w-full rounded-full bg-gradient-to-r from-spark-500 to-rose-500 px-5 py-3 text-sm font-semibold text-white">Закрыть</button>
            </section>
          </div>
        )}

        {showPersonalDataConsent && (
          <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm" role="presentation" onMouseDown={(e) => { if (e.target === e.currentTarget) setShowPersonalDataConsent(false); }}>
            <section role="dialog" aria-modal="true" aria-labelledby="personal-data-consent-title" className="glass max-h-[85vh] w-full max-w-lg overflow-y-auto rounded-3xl p-6 shadow-2xl">
              <div className="flex items-start justify-between gap-4">
                <div>
                  <p className="text-xs font-semibold uppercase tracking-wider text-orange-300">Искра · версия {PERSONAL_DATA_CONSENT_VERSION}</p>
                  <h2 id="personal-data-consent-title" className="mt-2 font-display text-xl font-bold">Согласие на обработку персональных данных</h2>
                </div>
                <button type="button" onClick={() => setShowPersonalDataConsent(false)} aria-label="Закрыть согласие" className="rounded-full p-2 text-white/55 hover:bg-white/10 hover:text-white"><X className="h-5 w-5" /></button>
              </div>
              <div className="mt-5 space-y-4 text-sm leading-6 text-white/75">
                <p className="rounded-xl border border-amber-400/30 bg-amber-400/10 p-3 text-xs text-amber-100">ПРОЕКТ СОГЛАСИЯ. Реквизиты оператора, сроки хранения, законные основания и процедура отзыва ещё не утверждены. Не использовать как окончательное юридическое согласие до проверки юристом.</p>
                <p>Оператор: [полное юридическое наименование или ФИО и правовой статус], адрес: [указать], контакт по вопросам данных: [указать]. Эти сведения обязательны к заполнению до запуска.</p>
                <div><h3 className="font-semibold text-white">Категории данных</h3><p>Email и ID аккаунта, никнейм, аватар, описание, интересы, добровольно указанные школа/класс, настройки приватности, данные о чатах, группах, сообщениях, приглашениях, Match, блокировках, жалобах и необходимых технических журналах.</p></div>
                <div><h3 className="font-semibold text-white">Цели и операции</h3><p>Создание и защита аккаунта, работа профиля, поиска, Match, личных и групповых сообщений, модерация и безопасность. В пределах этих целей могут выполняться сбор, запись, хранение, уточнение, использование, ограничение, удаление и уничтожение данных.</p></div>
                <div><h3 className="font-semibold text-white">Инфраструктура и сроки</h3><p>Тестовая БД Supabase находится в Ирландии (eu-west-1); Vercel используется для Preview. Регионы и договоры всех обработчиков и сроки хранения должны быть утверждены до использования реальных пользовательских данных.</p></div>
                <div><h3 className="font-semibold text-white">Отзыв и несовершеннолетние</h3><p>Способ и срок обработки отзыва: [указать]. Нужно отдельно определить возрастную модель и когда требуется согласие и проверка полномочий родителя/законного представителя.</p></div>
                <p className="text-xs text-white/50">Полный проект согласия: <a href="https://github.com/cernenkoyevgeniy-png/Iskra/blob/iskra/privacy-and-launch-readiness/docs/PERSONAL_DATA_CONSENT_DRAFT.md" target="_blank" rel="noreferrer" className="font-semibold text-orange-300 underline underline-offset-4">открыть черновик согласия</a>. Отметка здесь отдельна от Правил сообщества и от ознакомления с Политикой конфиденциальности.</p>
              </div>
              <button type="button" onClick={() => setShowPersonalDataConsent(false)} className="mt-6 w-full rounded-full bg-gradient-to-r from-spark-500 to-rose-500 px-5 py-3 text-sm font-semibold text-white">Закрыть</button>
            </section>
          </div>
        )}

        {showRules && (
          <div
            className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm"
            role="presentation"
            onMouseDown={(e) => { if (e.target === e.currentTarget) setShowRules(false); }}
          >
            <section
              role="dialog"
              aria-modal="true"
              aria-labelledby="community-rules-title"
              className="glass max-h-[85vh] w-full max-w-lg overflow-y-auto rounded-3xl p-6 shadow-2xl"
            >
              <div className="flex items-start justify-between gap-4">
                <div>
                  <p className="text-xs font-semibold uppercase tracking-wider text-orange-300">Искра · версия {COMMUNITY_RULES_VERSION}</p>
                  <h2 id="community-rules-title" className="mt-2 font-display text-xl font-bold">Правила сообщества</h2>
                </div>
                <button type="button" onClick={() => setShowRules(false)} aria-label="Закрыть правила" className="rounded-full p-2 text-white/55 hover:bg-white/10 hover:text-white">
                  <X className="h-5 w-5" />
                </button>
              </div>
              <div className="mt-5 space-y-4 text-sm leading-6 text-white/75">
                <p>Искра создана для безопасного общения и поиска друзей по интересам. Относись к другим участникам уважительно.</p>
                <div>
                  <h3 className="font-semibold text-white">1. Уважай других</h3>
                  <p>Запрещены травля, унижение, угрозы, шантаж, преследование и повторные нежелательные контакты.</p>
                </div>
                <div>
                  <h3 className="font-semibold text-white">2. Береги личные данные</h3>
                  <p>Не публикуй чужие адреса, телефоны, пароли, документы, местоположение, личную переписку и другие частные сведения без разрешения.</p>
                </div>
                <div>
                  <h3 className="font-semibold text-white">3. Не обманывай и не спамь</h3>
                  <p>Запрещены мошенничество, фишинг, выдача себя за другого человека, массовые рекламные сообщения и попытки получить чужой доступ к аккаунтам или деньги обманом.</p>
                </div>
                <div>
                  <h3 className="font-semibold text-white">4. Соблюдай границы</h3>
                  <p>Не выпрашивай у других личные или интимные материалы, не принуждай к общению и не пытайся обходить блокировки.</p>
                </div>
                <div>
                  <h3 className="font-semibold text-white">5. Не размещай опасный контент</h3>
                  <p>Запрещены угрозы насилия, призывы причинить вред и материалы, распространение которых запрещено для несовершеннолетних.</p>
                </div>
                <div>
                  <h3 className="font-semibold text-white">6. Используй жалобы и блокировку</h3>
                  <p>При нарушении правил пожалуйся на пользователя или заблокируй его. Не отвечай на угрозы и не пытайся самостоятельно разбираться с опасной ситуацией.</p>
                </div>
                <div>
                  <h3 className="font-semibold text-white">7. Модерация</h3>
                  <p>За нарушения возможны предупреждение, временное ограничение функций или блокировка аккаунта. Серьёзные случаи могут быть переданы ответственному взрослому или компетентным органам в соответствии с законом.</p>
                </div>
                <p className="rounded-xl border border-white/10 bg-white/[0.04] p-3 text-xs text-white/55">Продолжая регистрацию, ты подтверждаешь, что ознакомился(ась) с этими правилами и согласен(на) их соблюдать.</p>
              </div>
              <button type="button" onClick={() => setShowRules(false)} className="mt-6 w-full rounded-full bg-gradient-to-r from-spark-500 to-rose-500 px-5 py-3 text-sm font-semibold text-white">Понятно</button>
            </section>
          </div>
        )}

        <p className="mt-6 text-center text-xs text-white/40">
          Без телефона · без школы · без геолокации
        </p>
      </div>
    </div>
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
  onChange: (v: string) => void;
  type?: string;
  placeholder?: string;
  icon: React.ReactNode;
  autoComplete?: string;
}) {
  return (
    <label className="block">
      <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">
        {label}
      </span>
      <div className="relative">
        <span className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-white/40">
          {icon}
        </span>
        <input
          type={type}
          value={value}
          onChange={(e) => onChange(e.target.value)}
          placeholder={placeholder}
          autoComplete={autoComplete}
          required
          className="w-full rounded-xl border border-white/10 bg-ink-900/60 py-3 pl-10 pr-3.5 text-sm text-white placeholder-white/30 outline-none transition-colors focus:border-spark-500/60 focus:bg-ink-900/80"
        />
      </div>
    </label>
  );
}
