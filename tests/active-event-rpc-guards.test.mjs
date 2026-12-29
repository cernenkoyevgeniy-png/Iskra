import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const migration = await readFile(
  new URL('../supabase/migrations/20261224260000_require_active_accounts_for_event_rpcs.sql', import.meta.url),
  'utf8',
);

const guardedFunctions = [
  'iskra_rpc_create_event_submission',
  'iskra_rpc_list_events',
  'iskra_rpc_list_my_event_submissions',
  'iskra_rpc_join_event',
  'iskra_rpc_leave_event',
  'iskra_rpc_list_pending_events',
  'iskra_rpc_review_event',
  'iskra_rpc_create_match_submission',
  'iskra_rpc_list_my_match_submissions',
  'iskra_rpc_attach_match_cover_image',
  'iskra_rpc_add_match_comment_with_image',
  'iskra_rpc_count_new_reports',
];

test('event and match RPCs enforce active-account checks and preserve result signatures', () => {
  const definition = (name) => {
    const start = migration.indexOf('FUNCTION private.' + name + '(');
    assert.ok(start >= 0, 'missing function: ' + name);
    const end = migration.indexOf('$function$;', start);
    assert.ok(end > start, 'missing function body: ' + name);
    return migration.slice(start, end);
  };

  for (const name of guardedFunctions) {
    assert.match(
      definition(name),
      /IF me IS NULL OR NOT private\.is_current_user_active\(\)/,
      name + ' must reject inactive accounts before executing',
    );
  }

  assert.match(definition('iskra_rpc_list_my_match_submissions'), /image_path text/);
  assert.match(definition('iskra_rpc_list_pending_events'), /image_path text/);
});
