import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import type { Session, User } from '@supabase/supabase-js';
import { supabase, supabaseConfigured } from '@/lib/supabase';
import { AuthContext, type AuthContextValue } from '@/lib/authContext';
import type { Profile } from '@/lib/types';

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null);
  const [user, setUser] = useState<User | null>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [loading, setLoading] = useState(true);
  const [profileError, setProfileError] = useState<string | null>(null);
  const [recovery, setRecovery] = useState(false);
  const profileRequestId = useRef(0);

  const loadProfile = useCallback(async (uid: string) => {
    // A newer auth/profile request wins; a late response for a previous user
    // must never overwrite the currently authenticated user's profile.
    const requestId = ++profileRequestId.current;
    // Используем SECURITY DEFINER RPC, чтобы получить school/grade/show_school
    // (они не входят в публичный GRANT SELECT на profiles).
    const { data, error } = await supabase.rpc('get_profile_visible', { target_id: uid });
    if (requestId !== profileRequestId.current) return;
    if (error) {
      setProfile(null);
      setProfileError('Не удалось загрузить профиль. Проверь подключение и повтори попытку.');
      throw error;
    }
    if (!data) {
      setProfile(null);
      setProfileError('Профиль не найден. Попробуйте загрузить его ещё раз.');
      throw new Error('Профиль не найден');
    }
    setProfileError(null);
    setProfile(data as Profile);
  }, []);

  const refreshProfile = useCallback(async () => {
    if (user?.id) {
      setProfileError(null);
      await loadProfile(user.id);
    }
  }, [user?.id, loadProfile]);

  useEffect(() => {
    if (!supabaseConfigured) {
      // Keep the sign-in screen usable in an unconfigured Preview, without
      // initializing a session against a guessed URL or placeholder key.
      setSession(null);
      setUser(null);
      setProfile(null);
      setProfileError(null);
      setLoading(false);
      return;
    }

    let mounted = true;
    let authStateChanged = false;

    supabase.auth.getSession().then(({ data }) => {
      if (!mounted || authStateChanged) return;
      setSession(data.session);
      setUser(data.session?.user ?? null);
      const uid = data.session?.user?.id;
      const done = () => setLoading(false);
      if (uid) {
        loadProfile(uid)
          .catch((error) => {
            console.error('profile load failed', error);
            if (mounted) {
              setProfile(null);
              setProfileError('Не удалось загрузить профиль. Проверь подключение и повтори попытку.');
            }
          })
          .finally(() => { if (mounted) done(); });
      } else {
        setProfile(null);
        done();
      }
    }).catch((error) => {
      console.error('session load failed', error);
      if (mounted && !authStateChanged) {
        setSession(null);
        setUser(null);
        setProfile(null);
        setLoading(false);
      }
    });

    const pendingAuthTimers = new Set<ReturnType<typeof setTimeout>>();

    const { data: sub } = supabase.auth.onAuthStateChange((event, newSession) => {
      authStateChanged = true;

      // PASSWORD_RECOVERY only updates React state, so it is safe to handle
      // synchronously in the auth callback.
      if (event === 'PASSWORD_RECOVERY') {
        profileRequestId.current += 1;
        setRecovery(true);
        setSession(newSession);
        setUser(newSession?.user ?? null);
        setLoading(false);
        return;
      }

      // Supabase auth callbacks run while its internal auth lock is held.
      // Schedule Supabase RPC work after the callback returns to avoid a
      // re-entrant auth-lock deadlock during sign-in/session refresh.
      const timer = setTimeout(() => {
        pendingAuthTimers.delete(timer);
        if (!mounted) return;

        void (async () => {
          setSession(newSession);
          setUser(newSession?.user ?? null);
          const uid = newSession?.user?.id;
          try {
            if (uid) {
              await loadProfile(uid);
            } else {
              profileRequestId.current += 1;
              setProfile(null);
              setProfileError(null);
            }
          } catch (error) {
            console.error('profile load failed after auth change', error);
            setProfile(null);
          } finally {
            if (mounted) setLoading(false);
          }
        })();
      }, 0);
      pendingAuthTimers.add(timer);
    });

    return () => {
      mounted = false;
      for (const timer of pendingAuthTimers) clearTimeout(timer);
      pendingAuthTimers.clear();
      sub.subscription.unsubscribe();
    };
  }, [loadProfile]);

  const signOut = useCallback(async () => {
    profileRequestId.current += 1;
    await supabase.auth.signOut();
    setProfile(null);
    setProfileError(null);
    setRecovery(false);
  }, []);

  const clearRecovery = useCallback(() => setRecovery(false), []);

  const value = useMemo<AuthContextValue>(
    () => ({ session, user, profile, loading, profileError, recovery, refreshProfile, signOut, clearRecovery }),
    [session, user, profile, loading, profileError, recovery, refreshProfile, signOut, clearRecovery],
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}
