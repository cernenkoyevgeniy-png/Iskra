const PROJECT_HOST_PATTERN = /^[a-z0-9]{20}\\.supabase\\.co$/;

function parseSupabaseOrigin(value) {
  if (typeof value !== 'string' || value.length === 0) {
    throw new Error('VITE_SUPABASE_URL must be set for every Vercel deployment.');
  }

  let parsed;
  try {
    parsed = new URL(value);
  } catch {
    throw new Error('VITE_SUPABASE_URL must be a valid HTTPS Supabase project URL.');
  }

  if (
    parsed.protocol !== 'https:' ||
    !PROJECT_HOST_PATTERN.test(parsed.hostname) ||
    parsed.username !== '' ||
    parsed.password !== '' ||
    parsed.port !== '' ||
    parsed.pathname !== '/' ||
    parsed.search !== '' ||
    parsed.hash !== ''
  ) {
    throw new Error('VITE_SUPABASE_URL must be the HTTPS origin of a Supabase project.');
  }

  return parsed;
}

export function createVercelConfig(supabaseUrl) {
  const parsedSupabaseUrl = parseSupabaseOrigin(supabaseUrl);
  const connectSources = [
    "'self'",
    parsedSupabaseUrl.origin,
    `wss://${parsedSupabaseUrl.host}`,
  ].join(' ');
  const imageSources = [
    "'self'",
    'data:',
    'blob:',
    parsedSupabaseUrl.origin,
  ].join(' ');

  const contentSecurityPolicy = [
    "default-src 'self'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
    "object-src 'none'",
    "script-src 'self'",
    "style-src 'self' 'unsafe-inline'",
    "font-src 'self' data:",
    `img-src ${imageSources}`,
    `connect-src ${connectSources}`,
    "worker-src 'self' blob:",
    "media-src 'self' blob:",
    'upgrade-insecure-requests',
  ].join('; ');

  return {
    rewrites: [
      {
        source: '/admin',
        destination: '/',
      },
    ],
    headers: [
      {
        source: '/(.*)',
        headers: [
          { key: 'X-Content-Type-Options', value: 'nosniff' },
          { key: 'X-Frame-Options', value: 'DENY' },
          { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
          { key: 'Permissions-Policy', value: 'camera=(), microphone=(), geolocation=()' },
          { key: 'Strict-Transport-Security', value: 'max-age=31536000' },
          { key: 'Content-Security-Policy', value: contentSecurityPolicy },
        ],
      },
    ],
  };
}
