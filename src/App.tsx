import { lazy, Suspense, useCallback, useEffect, useState } from 'react';
import { AuthProvider } from '@/lib/auth';
import AppErrorBoundary from '@/components/AppErrorBoundary';
import { supabase } from '@/lib/supabase';
import { getUnreadTotal } from '@/lib/messages';
import { countMyUnreadMatchNotifications } from '@/lib/matches';
import { countMyUnreadActivityNotifications } from '@/lib/activity';
import { useAuth } from '@/lib/authContext';
import { Loader2 } from 'lucide-react';
import SparkMark from '@/components/SparkMark';

import AuthScreen from '@/components/AuthScreen';
import ResetPasswordScreen from '@/components/ResetPasswordScreen';
import AccountRestrictionScreen from '@/components/AccountRestrictionScreen';
import { getMyAccountEnforcementStatus, type AccountRestriction } from '@/lib/accountSafety';
import AppNav, { type Tab } from '@/components/AppNav';
const PeoplePage = lazy(() => import('@/components/PeoplePage'));
const HomePage = lazy(() => import('@/components/HomePage'));
const MatchPage = lazy(() => import('@/components/MatchPage'));
const ChatsPage = lazy(() => import('@/components/ChatsPage'));
const GroupsPage = lazy(() => import('@/components/GroupsPage'));
const EventsPage = lazy(() => import('@/components/EventsPage'));
const MatchesPage = lazy(() => import('@/components/MatchesPage'));
const ProfilePage = lazy(() => import('@/components/ProfilePage'));
const ModerationPage = lazy(() => import('@/components/ModerationPage'));
const ActivityPage = lazy(() => import('@/components/ActivityPage'));

type SafetyRole = 'operator' | 'appeal_reviewer' | 'none' | 'conflict';

function AppShell({ isModerator, safetyRole, initialTab }: { isModerator: boolean; safetyRole: SafetyRole; initialTab: Tab }) {
  const { user } = useAuth();
  // Direct /admin navigation is supported, while the moderator UI remains role-gated.
  const [tab, setTab] = useState<Tab>(initialTab);
  const [peopleInitialSport, setPeopleInitialSport] = useState<string | null>(null);
  const [chatWith, setChatWith] = useState<string | null>(null);
  const [newReportCount, setNewReportCount] = useState(0);
  const [unreadMessagesCount, setUnreadMessagesCount] = useState<number | null>(null);
  const [unreadMatchNotificationsCount, setUnreadMatchNotificationsCount] = useState<number | null>(null);
  const [unreadActivityCount, setUnreadActivityCount] = useState<number | null>(null);
  const clearInitialChat = useCallback(() => setChatWith(null), []);

  const refreshActivityCount = useCallback(async () => {
    if (!user?.id) {
      setUnreadActivityCount(0);
      return;
    }
    try {
      const count = await countMyUnreadActivityNotifications();
      setUnreadActivityCount(count);
    } catch {
      setUnreadActivityCount(null);
      console.warn('Could not refresh the unread activity counter');
    }
  }, [user?.id]);

  useEffect(() => {
    setUnreadActivityCount(null);
    if (!user?.id) {
      setUnreadActivityCount(0);
      return;
    }
    let active = true;
    let inFlight = false;
    const refresh = async () => {
      if (!active || inFlight) return;
      inFlight = true;
      await refreshActivityCount();
      inFlight = false;
    };
    void refresh();
    const timer = window.setInterval(() => {
      if (document.visibilityState !== 'hidden') void refresh();
    }, 30000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, [refreshActivityCount, user?.id]);

  // A role revocation must also close an already-open moderation view.
  useEffect(() => {
    if (isModerator || tab !== 'moderation') return;
    setTab('home');
    if (window.location.pathname === '/admin' || window.location.pathname === '/admin/') {
      window.history.replaceState(null, '', '/');
    }
  }, [isModerator, tab]);

  // A lightweight in-app reminder for signed-in moderators. This is not a
  // substitute for a staffed duty rota or an external alerting channel.
  useEffect(() => {
    // Never carry a previous account's moderator badge into a session switch.
    setNewReportCount(0);
    if (!isModerator) return;

    let active = true;
    let inFlight = false;
    const refreshNewReportCount = async () => {
      if (inFlight) return;
      inFlight = true;
      try {
        const { data: safetyRole, error: roleError } = await supabase.rpc('get_my_safety_role');
        if (roleError || safetyRole !== 'operator') {
          if (active) setNewReportCount(0);
          return;
        }
        const { data, error } = await supabase.rpc('count_new_reports');
        if (active && !error) {
          const count = Number(data);
          setNewReportCount(Number.isFinite(count) ? Math.max(0, count) : 0);
        }
      } catch {
        console.warn('Could not refresh the moderator report counter');
      } finally {
        inFlight = false;
      }
    };

    void refreshNewReportCount();
    const timer = window.setInterval(() => { void refreshNewReportCount(); }, 30000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, [isModerator, user?.id]);

  useEffect(() => {
    if (!user?.id) {
      setUnreadMessagesCount(0);
      return;
    }

    let active = true;
    let inFlight = false;
    // null means the initial count for this signed-in account is not known yet.
    // Never carry another account's count across a session switch.
    setUnreadMessagesCount(null);
    const refreshUnreadCount = async () => {
      if (inFlight) return;
      inFlight = true;
      try {
        const count = await getUnreadTotal();
        if (active) setUnreadMessagesCount(count);
      } catch {
        if (active) setUnreadMessagesCount(null);
        console.warn('Could not refresh the unread message counter');
      } finally {
        inFlight = false;
      }
    };

    void refreshUnreadCount();
    const timer = window.setInterval(() => { void refreshUnreadCount(); }, 30000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, [user?.id]);

  useEffect(() => {
    // null means the server count is not known yet (or the request failed).
    // Never present an unavailable count as a misleading zero.
    setUnreadMatchNotificationsCount(null);
    if (!user?.id) return;

    let active = true;
    let inFlight = false;
    const refreshMatchNotificationCount = async () => {
      if (inFlight) return;
      inFlight = true;
      try {
        const count = await countMyUnreadMatchNotifications();
        if (active) setUnreadMatchNotificationsCount(count);
      } catch {
        if (active) setUnreadMatchNotificationsCount(null);
        console.warn('Could not refresh the unread match notification counter');
      } finally {
        inFlight = false;
      }
    };

    void refreshMatchNotificationCount();
    const timer = window.setInterval(() => { void refreshMatchNotificationCount(); }, 30000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, [user?.id]);

  const navigateTo = (nextTab: Tab) => {
    setTab(nextTab);
    if (nextTab !== 'people') setPeopleInitialSport(null);
    if (nextTab === 'moderation') {
      window.history.replaceState(null, '', '/admin');
    } else if (window.location.pathname.replace(/\/+$/, '') === '/admin') {
      window.history.replaceState(null, '', '/');
    }
  };

  const selectSport = (sportKey: string) => {
    setPeopleInitialSport(sportKey);
    setTab('people');
  };

  const openChat = (userId: string) => {
    setChatWith(userId);
    navigateTo('chats');
  };

  return (
    <div className="relative min-h-screen bg-ink-950 text-white">
      <AppNav tab={tab} onChange={navigateTo} isModerator={isModerator} newReportsCount={newReportCount} unreadMessagesCount={unreadMessagesCount} unreadMatchNotificationsCount={unreadMatchNotificationsCount} unreadActivityCount={unreadActivityCount} />
      <main className="app-shell-main">
        <Suspense fallback={
          <div className="flex min-h-[50vh] items-center justify-center" role="status" aria-live="polite">
            <Loader2 className="h-6 w-6 animate-spin text-white/45" />
          </div>
        }>
          {tab === 'home' && <HomePage onNavigate={navigateTo} onOpenChat={openChat} onSelectSport={selectSport} />}
          {tab === 'match' && <MatchPage onOpenChat={openChat} />}
          {tab === 'matches' && (
            <MatchesPage
              onNotificationRead={() => setUnreadMatchNotificationsCount((current) =>
                current === null ? null : Math.max(0, current - 1)
              )}
            />
          )}
          {tab === 'people' && <PeoplePage onOpenChat={openChat} initialSport={peopleInitialSport} />}
          {tab === 'chats' && (
            <ChatsPage
              initialUserId={chatWith}
              onClearInitial={clearInitialChat}
              onOpenGroups={() => setTab('communities')}
            />
          )}
          {tab === 'communities' && <GroupsPage onBack={() => setTab('people')} />}
          {tab === 'events' && <EventsPage />}
          {tab === 'activity' && <ActivityPage onNavigate={navigateTo} onOpenChat={openChat} onUnreadCountChange={refreshActivityCount} />}
          {tab === 'profile' && <ProfilePage />}
          {tab === 'moderation' && isModerator && <ModerationPage key={safetyRole} />}
        </Suspense>
      </main>
    </div>
  );
}

function Gate() {
  const { session, user, profile, loading, profileError, recovery, refreshProfile, signOut } = useAuth();
  const [restriction, setRestriction] = useState<AccountRestriction | null>(null);
  const [restrictionChecking, setRestrictionChecking] = useState(false);
  const [restrictionCheckError, setRestrictionCheckError] = useState(false);
  const [restrictionStatusToken, setRestrictionStatusToken] = useState<string | null>(null);
  const moderatorClaimPresent = user?.app_metadata?.role === 'moderator';
  const currentAccessToken = session?.access_token ?? null;
  const [safetyRole, setSafetyRole] = useState<SafetyRole | null>(null);
  const [safetyRoleToken, setSafetyRoleToken] = useState<string | null>(null);

  // app_metadata is only a hint to decide whether to query the privileged role.
  // The actual UI grant comes from the live owner-controlled assignment ledger.
  useEffect(() => {
    setSafetyRole(null);
    setSafetyRoleToken(null);
    if (!currentAccessToken || loading || recovery || !moderatorClaimPresent) return;

    let active = true;
    let inFlight = false;
    const refreshSafetyRole = async () => {
      if (!active || inFlight) return;
      inFlight = true;
      try {
        const { data, error } = await supabase.rpc('get_my_safety_role');
        if (!active) return;
        const verifiedRole: SafetyRole =
          data === 'operator' || data === 'appeal_reviewer' || data === 'conflict'
            ? data
            : 'none';
        setSafetyRole(error ? 'none' : verifiedRole);
        setSafetyRoleToken(currentAccessToken);
      } catch {
        if (active) {
          // A failed role lookup must never grant the moderation interface.
          setSafetyRole('none');
          setSafetyRoleToken(currentAccessToken);
        }
      } finally {
        inFlight = false;
      }
    };

    void refreshSafetyRole();
    const timer = window.setInterval(() => {
      if (document.visibilityState !== 'hidden') void refreshSafetyRole();
    }, 15000);
    return () => {
      active = false;
      window.clearInterval(timer);
    };
  }, [currentAccessToken, loading, recovery, moderatorClaimPresent]);

  useEffect(() => {
    let active = true;
    let firstCheck = true;
    let checkInFlight = false;
    let timer: number | null = null;

    if (!session || loading || recovery) {
      setRestriction(null);
      setRestrictionChecking(false);
      setRestrictionCheckError(false);
      setRestrictionStatusToken(null);
      return () => { active = false; };
    }

    setRestriction(null);
    setRestrictionChecking(true);
    setRestrictionCheckError(false);

    const checkRestriction = async () => {
      if (!active || checkInFlight) return;
      checkInFlight = true;
      try {
        const value = await getMyAccountEnforcementStatus();
        if (active) {
          setRestriction(value);
          setRestrictionCheckError(false);
          setRestrictionStatusToken(session.access_token);
        }
      } catch {
        // Fail closed in the UI when restriction state cannot be verified.
        // RLS and guarded RPCs independently enforce the server-side decision.
        if (active) {
          setRestrictionCheckError(true);
          setRestrictionStatusToken(null);
        }
      } finally {
        checkInFlight = false;
        if (active && firstCheck) setRestrictionChecking(false);
        firstCheck = false;
      }
    };

    void checkRestriction();
    // A user may be restricted while already signed in. Re-check periodically
    // only while this tab is visible; database RPCs remain authoritative.
    timer = window.setInterval(() => {
      if (document.visibilityState !== 'hidden') void checkRestriction();
    }, 30000);

    return () => {
      active = false;
      if (timer !== null) window.clearInterval(timer);
    };
  }, [session, loading, recovery]);

  const refreshAccountAccess = async () => {
    const accessToken = session?.access_token;
    if (!accessToken) {
      setRestrictionCheckError(true);
      throw new Error('Требуется активная сессия для проверки доступа.');
    }

    setRestrictionChecking(true);
    setRestrictionCheckError(false);
    try {
      const currentRestriction = await getMyAccountEnforcementStatus();
      setRestriction(currentRestriction);
      setRestrictionCheckError(false);
      setRestrictionStatusToken(accessToken);
      if (!currentRestriction) await refreshProfile();
    } catch (error) {
      setRestrictionCheckError(true);
      setRestrictionStatusToken(null);
      throw error;
    } finally {
      setRestrictionChecking(false);
    }
  };

  if (loading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-ink-950">
        <div className="flex flex-col items-center gap-4">
          <SparkMark className="h-12 w-12" animate />
          <Loader2 className="h-5 w-5 animate-spin text-white/50" />
        </div>
      </div>
    );
  }

  if (!session) return <AuthScreen />;

  // Восстановление пароля: сессия есть, но показываем форму нового пароля.
  if (recovery) return <ResetPasswordScreen />;

  // Restriction state belongs to the access token that was checked. On a
  // fast account switch, never render the previous account's appeal details
  // while the new session's status request is still in flight.
  const restrictionStatusVerified = Boolean(
    session.access_token && restrictionStatusToken === session.access_token
  );

  // A restricted user gets a minimal appeal-only screen only after the current
  // session has verified its own restriction state.
  if (restriction && restrictionStatusVerified) {
    return <AccountRestrictionScreen key={restriction.enforcement_id} restriction={restriction} onRefresh={refreshAccountAccess} onSignOut={signOut} />;
  }

  // Never render ordinary app sections until the restriction status has been
  // confirmed. A failed status RPC is an unknown state, not "unrestricted".

  if (restrictionChecking || restrictionCheckError || !restrictionStatusVerified) {
    return (
      <main className="flex min-h-screen items-center justify-center bg-ink-950 px-5 text-white">
        <section className="w-full max-w-sm rounded-3xl border border-white/10 bg-ink-900 p-6 text-center">
          <Loader2 className="mx-auto h-10 w-10 text-white/60" />
          <h1 className="mt-4 font-display text-lg font-bold">Проверяем доступ к аккаунту</h1>
          <p role={restrictionCheckError ? 'alert' : 'status'} className="mt-2 text-sm leading-6 text-white/55">
            {restrictionCheckError
              ? 'Не удалось подтвердить статус аккаунта. Обычные разделы временно закрыты до успешной проверки.'
              : 'Пожалуйста, подожди завершения проверки безопасности.'}
          </p>
          {restrictionCheckError && (
            <>
              <button
                type="button"
                onClick={() => void refreshAccountAccess().catch(() => undefined)}
                className="mt-5 w-full rounded-full bg-gradient-to-r from-spark-500 to-spark-600 py-3 text-sm font-semibold"
              >
                Повторить проверку
              </button>
              <button
                type="button"
                onClick={() => void signOut()}
                className="mt-2 w-full rounded-full border border-white/15 py-3 text-sm text-white/75"
              >
                Выйти из аккаунта
              </button>
            </>
          )}
        </section>
      </main>
    );
  }

  if (!profile) {
    if (restrictionChecking) {
      return <div className="flex min-h-screen items-center justify-center bg-ink-950"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>;
    }
    return (
      <div className="flex min-h-screen items-center justify-center bg-ink-950 px-5 text-white">
        <div className="w-full max-w-sm rounded-3xl border border-white/10 bg-ink-900 p-6 text-center">
          <SparkMark className="mx-auto h-12 w-12" />
          <h1 className="mt-4 font-display text-lg font-bold">Не удалось загрузить профиль</h1>
          <p role="alert" className="mt-2 text-sm text-white/55">{profileError ?? 'Профиль пока недоступен.'}</p>
          <button onClick={() => void refreshProfile().catch(() => undefined)} className="mt-5 w-full rounded-full bg-gradient-to-r from-spark-500 to-spark-600 py-3 text-sm font-semibold">Повторить</button>
          <button onClick={() => void signOut()} className="mt-2 w-full rounded-full border border-white/15 py-3 text-sm text-white/75">Выйти из аккаунта</button>
        </div>
      </div>
    );
  }

  const safetyRoleVerified = Boolean(currentAccessToken && safetyRoleToken === currentAccessToken);
  const isModerator = Boolean(
    moderatorClaimPresent && safetyRoleVerified
      && (safetyRole === 'operator' || safetyRole === 'appeal_reviewer')
  );
  const isAdminRoute = window.location.pathname === '/admin' || window.location.pathname === '/admin/';

  if (isAdminRoute && moderatorClaimPresent && !safetyRoleVerified) {
    return (
      <main className="flex min-h-screen items-center justify-center bg-ink-950 px-5 text-white">
        <section className="w-full max-w-sm rounded-3xl border border-white/10 bg-ink-900 p-6 text-center">
          <Loader2 className="mx-auto h-8 w-8 animate-spin text-white/60" />
          <h1 className="mt-4 font-display text-lg font-bold">Проверяем права безопасности</h1>
          <p role="status" className="mt-2 text-sm text-white/55">Доступ к служебному разделу проверяется по актуальному назначению.</p>
        </section>
      </main>
    );
  }

  if (isAdminRoute && !isModerator) {
    return (
      <main className="flex min-h-screen items-center justify-center bg-ink-950 px-5 text-white">
        <section className="w-full max-w-sm rounded-3xl border border-white/10 bg-ink-900 p-6 text-center">
          <h1 className="font-display text-xl font-bold">Доступ запрещён</h1>
          <p className="mt-2 text-sm text-white/55">Эта страница доступна только модераторам Искры.</p>
          <a href="/" className="mt-5 inline-flex rounded-full bg-white/10 px-5 py-2.5 text-sm font-semibold text-white hover:bg-white/15">
            Вернуться в Искру
          </a>
        </section>
      </main>
    );
  }

  return <AppShell key={user?.id ?? 'signed-out'} isModerator={isModerator} safetyRole={safetyRole ?? 'none'} initialTab={isAdminRoute ? 'moderation' : 'home'} />;
}

export default function App() {
  return (
    <AppErrorBoundary>
      <AuthProvider>
        <Gate />
      </AuthProvider>
    </AppErrorBoundary>
  );
}
