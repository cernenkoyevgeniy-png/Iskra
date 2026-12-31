import { createVercelConfig } from './scripts/vercelConfig.mjs';

// Resolve the project-specific Supabase origin at Vercel build time. Preview
// and Production therefore receive different connect-src allowlists. Missing
// or malformed configuration fails the deployment closed instead of widening
// CSP to arbitrary HTTPS/WebSocket endpoints.
export const config = createVercelConfig(process.env.VITE_SUPABASE_URL);
