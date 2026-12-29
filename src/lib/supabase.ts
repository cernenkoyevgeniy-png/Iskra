import { createClient } from '@supabase/supabase-js';

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined;

export const supabaseConfigured = Boolean(url && anonKey);

if (!supabaseConfigured) {
  console.warn('Supabase env vars are missing');
}

// A missing Preview configuration must never silently send Auth requests to
// localhost or another guessed host. The disabled fetch is also a final
// safeguard if a future component accidentally invokes the client.
const unavailableFetch: typeof fetch = async () => {
  throw new Error('Supabase is not configured for this deployment.');
};

export const supabase = createClient(
  url ?? 'https://supabase-not-configured.invalid',
  anonKey ?? 'supabase-not-configured',
  {
    auth: {
      persistSession: supabaseConfigured,
      autoRefreshToken: supabaseConfigured,
      detectSessionInUrl: supabaseConfigured,
    },
    global: {
      fetch: supabaseConfigured ? fetch.bind(globalThis) : unavailableFetch,
    },
  },
);
