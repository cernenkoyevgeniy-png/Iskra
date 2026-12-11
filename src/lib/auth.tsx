import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from 'react';
import type { Session, User } from '@supabase/supabase-js';
import { supabase } from '@/lib/supabase';
import type { Profile } from '@/lib/types';

type AuthContextValue = {
  session: Session | null;
  user: User | null;
  profile: Profile | null;
  loading: boolean;
  profileError: string | null;
  recovery: boolean;
  refreshProfile: () => Promise<void>;
  signOut: () => Promise<void>;
  clearRecovery: () => void;
};

const AuthContext = createContext<AuthContextValue | undefined>(undefined);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null);
  const [user, setUser] = useState<User | null>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [loading, setLoading] = useState(true);
  const [profileError, setProfileError] = useState<string | null>(null);
  const [recovery, setRecovery] = useState(false);

  const loadProfile = async (uid: string) => {
    // Используем SECURITY DEFINER RPC, чтобы получить school/grade/show_school
    // (они не входят в публичный GRANT SELECT на profiles).
    const { data, error } = await supabase.rpc('get_profile_visible', { target_id: uid });
    if (error) {
      setProfile(null);
      setProfileError(error.message);
      throw error;
    }
    if (!data) {
      setProfile(null);
      setProfileError('Профиль не найден. Попробуйте загрузить его ещё раз.');
      throw new Error('Профиль не найден');
    }
    setProfileError(null);
    setProfile(data as Profile);
  };

  const refreshProfile = async () => {
    if (user?.id) {
      setProfileError(null);
      await loadProfile(user.id);
    }
  };

  useEffect(() => {
    let mounted = true;

    supabase.auth.getSession().then(({ data }) => {
      if (!mounted) return;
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
              setProfileError(error instanceof Error ? error.message : 'Не удалось загрузить профиль');
            }
          })
          .finally(() => { if (mounted) done(); });
      } else {
        setProfile(null);
        done();
      }
    }).catch((error) => {
      console.error('session load failed', error);
      if (mounted) {
        setSession(null);
        setUser(null);
        setProfile(null);
        setLoading(false);
      }
    });

    const { data: sub } = supabase.auth.onAuthStateChange((event, newSession) => {
      (async () => {
        // PASSWORD_RECOVERY: пользователь кликнул по ссылке сброса пароля.
        // Сессия есть, но мы показываем форму установки нового пароля
        // вместо перехода в приложение.
        if (event === 'PASSWORD_RECOVERY') {
          setRecovery(true);
          setSession(newSession);
          setUser(newSession?.user ?? null);
          setLoading(false);
          return;
        }
        setSession(newSession);
        setUser(newSession?.user ?? null);
        const uid = newSession?.user?.id;
        try {
          if (uid) {
            await loadProfile(uid);
          } else {
            setProfile(null);
          }
        } catch (error) {
          console.error('profile load failed after auth change', error);
          setProfile(null);
        } finally {
          setLoading(false);
        }
      })();
    });

    return () => {
      mounted = false;
      sub.subscription.unsubscribe();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const signOut = async () => {
    await supabase.auth.signOut();
    setProfile(null);
    setProfileError(null);
    setRecovery(false);
  };

  const clearRecovery = () => setRecovery(false);

  const value = useMemo<AuthContextValue>(
    () => ({ session, user, profile, loading, profileError, recovery, refreshProfile, signOut, clearRecovery }),
    [session, user, profile, loading, profileError, recovery],
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used within AuthProvider');
  return ctx;
}
