import { supabase } from '@/lib/supabase';

type ErrorCategory = 'render' | 'runtime' | 'promise';
type ErrorComponent = 'AppErrorBoundary' | 'window.error' | 'window.unhandledrejection';

// Deliberately send only a category, a sanitized error class and a fixed source.
// Never send exception messages, stack traces, URLs, request bodies or tokens.
export function reportClientError(
  category: ErrorCategory,
  errorName: string,
  component: ErrorComponent,
): void {
  const safeName = errorName.replace(/[^A-Za-z0-9_. -]/g, '').slice(0, 80) || 'Error';
  void Promise.resolve(supabase.rpc('report_client_error', {
    p_category: category,
    p_error_name: safeName,
    p_component: component,
  })).then(({ error }) => {
    if (error) console.warn('Client error telemetry was not accepted.');
  }).catch(() => {
    // Telemetry must never create a second unhandled rejection or block the UI.
  });
}
