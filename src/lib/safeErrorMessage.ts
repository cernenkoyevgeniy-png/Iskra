/**
 * Convert an unknown backend/provider failure into operation-specific UI copy.
 * Raw Supabase/PostgREST/Postgres messages may contain schema details, identifiers
 * or user data and must not be surfaced directly in browser UI.
 */
export function safeErrorMessage(error: unknown, fallback: string): string {
  void error;
  return fallback;
}
