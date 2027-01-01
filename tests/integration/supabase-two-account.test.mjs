import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { createClient } from '@supabase/supabase-js';
import { isAllowedLocalSupabaseTarget, isAllowedStagingSupabaseTarget } from './staging-target.mjs';

const url = process.env.ISKRA_TEST_SUPABASE_URL ?? '';
const stagingProjectRef = process.env.ISKRA_STAGING_SUPABASE_PROJECT_REF ?? '';
const anonKey = process.env.ISKRA_TEST_SUPABASE_ANON_KEY ?? '';
const emailA = process.env.ISKRA_TEST_USER_A_EMAIL ?? '';
const passwordA = process.env.ISKRA_TEST_USER_A_PASSWORD ?? '';
const emailB = process.env.ISKRA_TEST_USER_B_EMAIL ?? '';
const passwordB = process.env.ISKRA_TEST_USER_B_PASSWORD ?? '';

const hasTwoAccounts = Boolean(anonKey && emailA && passwordA && emailB && passwordB);
const remoteIntegrationEnabled =
  process.env.ISKRA_RUN_INTEGRATION_TESTS === 'true' &&
  hasTwoAccounts &&
  isAllowedStagingSupabaseTarget(url, stagingProjectRef);
const localIntegrationEnabled =
  process.env.ISKRA_RUN_LOCAL_INTEGRATION_TESTS === 'true' &&
  hasTwoAccounts &&
  isAllowedLocalSupabaseTarget(url);
const integrationEnabled = remoteIntegrationEnabled || localIntegrationEnabled;

const skipReason =
  'Integration tests are opt-in. Use two disposable accounts with the exact loopback Supabase target in local CI, or a separately declared HTTPS staging project; see docs/INTEGRATION_TESTS.md.';

test('Supabase two-account integration: private-schema isolation, groups, DMs, privacy and block filtering', {
  skip: integrationEnabled ? false : skipReason,
}, async () => {
  const makeClient = () =>
    createClient(url, anonKey, {
      auth: {
        autoRefreshToken: false,
        persistSession: false,
        detectSessionInUrl: false,
      },
    });

  const authSettingsResponse = await fetch(new URL('/auth/v1/settings', url), {
    headers: { apikey: anonKey, Accept: 'application/json' },
    signal: AbortSignal.timeout(15000),
  });
  assert.equal(
    authSettingsResponse.status,
    200,
    'Supabase Auth settings must be readable before security acceptance',
  );
  const authSettings = await authSettingsResponse.json().catch(() => null);
  assert.equal(
    authSettings?.disable_signup,
    true,
    remoteIntegrationEnabled
      ? 'Hosted staging must disable public signup at the Auth service; a closed frontend button is not sufficient'
      : 'Local CI must disable public signup at the Auth service; a closed frontend button is not sufficient',
  );

  // Verify the actual public Auth endpoint rejects registration, not just
  // that the settings payload advertises the disabled state.
  const signupProbe = await fetch(new URL('/auth/v1/signup', url), {
    method: 'POST',
    headers: {
      apikey: anonKey,
      'Content-Type': 'application/json',
      Accept: 'application/json',
    },
    body: JSON.stringify({
      email: `iskra-signup-disabled-${randomUUID()}@example.invalid`,
      password: `CI-disabled-signup-${randomUUID()}-Aa9!`,
    }),
    signal: AbortSignal.timeout(15000),
  });
  const signupProbePayload = await signupProbe.json().catch(() => null);
  assert.ok(
    signupProbe.status >= 400 && signupProbe.status < 500,
    `Public Auth signup must be rejected with a client error (received HTTP ${signupProbe.status})`,
  );
  assert.equal(
    signupProbePayload?.access_token ?? null,
    null,
    'Disabled public signup must never issue an access token',
  );

  const accountA = makeClient();
  const accountB = makeClient();
  // Group ownership can transfer to Account B during this lifecycle test.
  let groupOwnerClient = accountA;
  let userA;
  let userB;
  let groupId;
  let blockCreated = false;
  let originalDmPrivacy;
  let originalHiddenFromMatch;
  let originalCityB;
  let publicGroupAId;
  let publicGroupBId;

  const ensureNoError = (error, context) => {
    assert.equal(error, null, `${context}: ${error?.message ?? 'unexpected error'}`);
  };

  const assertPrivateSchemaIsNotExposed = async (accessToken, roleLabel) => {
    const headers = {
      apikey: anonKey,
      Authorization: `Bearer ${accessToken}`,
      Accept: 'application/json',
    };

    // The private schema intentionally has USAGE and selected EXECUTE grants
    // for authenticated users so public SECURITY INVOKER wrappers can call
    // internal helpers. It must still be excluded from PostgREST's exposed
    // schema allow-list. A direct RPC probe is therefore stronger than a
    // table-grant-only check.
    const relationResponse = await fetch(
      new URL('/rest/v1/account_enforcements?select=id', url),
      {
        headers: { ...headers, 'Accept-Profile': 'private' },
        signal: AbortSignal.timeout(15000),
      },
    );
    const relationPayload = await relationResponse.json().catch(() => null);
    assert.equal(
      relationResponse.status,
      406,
      `private relation request for ${roleLabel} must be rejected by the Data API schema allow-list`,
    );
    assert.equal(
      relationPayload?.code,
      'PGRST106',
      `private relation request for ${roleLabel} must fail because private is not an exposed schema`,
    );

    const rpcResponse = await fetch(
      new URL('/rest/v1/rpc/is_current_user_active', url),
      {
        method: 'POST',
        headers: {
          ...headers,
          'Content-Type': 'application/json',
          'Content-Profile': 'private',
        },
        body: '{}',
        signal: AbortSignal.timeout(15000),
      },
    );
    const rpcPayload = await rpcResponse.json().catch(() => null);
    assert.equal(
      rpcResponse.status,
      406,
      `private helper RPC request for ${roleLabel} must be rejected by the Data API schema allow-list`,
    );
    assert.equal(
      rpcPayload?.code,
      'PGRST106',
      `private helper RPC request for ${roleLabel} must fail because private is not an exposed schema`,
    );
  };

  try {
    const [signInA, signInB] = await Promise.all([
      accountA.auth.signInWithPassword({ email: emailA, password: passwordA }),
      accountB.auth.signInWithPassword({ email: emailB, password: passwordB }),
    ]);
    ensureNoError(signInA.error, 'Account A sign-in');
    ensureNoError(signInB.error, 'Account B sign-in');
    await assertPrivateSchemaIsNotExposed(anonKey, 'anon');
    await assertPrivateSchemaIsNotExposed(signInA.data.session?.access_token ?? '', 'Account A');
    await assertPrivateSchemaIsNotExposed(signInB.data.session?.access_token ?? '', 'Account B');
    userA = signInA.data.user;
    userB = signInB.data.user;
    assert.ok(userA?.id, 'Account A must be authenticated');
    assert.ok(userB?.id, 'Account B must be authenticated');
    assert.notEqual(userA.id, userB.id, 'Integration accounts must be different users');

    // The legacy three-argument overload has no city constraint and must not
    // remain callable. Only the authenticated four-argument RPC is supported.
    const legacyCitylessSearch = await accountA.rpc('search_profiles', {
      nick_query: '',
      interest_filter: null,
      limit_count: 10,
    });
    assert.ok(
      legacyCitylessSearch.error,
      'The city-less profile search overload must be denied to authenticated clients',
    );

    const cityScopedSearch = await accountA.rpc('search_profiles', {
      nick_query: '',
      interest_filter: null,
      limit_count: 10,
      city_filter: '__iskra_ci_no_such_city__',
    });
    ensureNoError(cityScopedSearch.error, 'Call city-scoped profile search');
    assert.deepEqual(
      cityScopedSearch.data ?? [],
      [],
      'The city-scoped profile search must honour its explicit city filter',
    );

    // The legacy one-argument Match-card RPC omits city scope and must be denied.
    const legacyCitylessMatchCards = await accountA.rpc('get_match_cards', {
      limit_count: 10,
    });
    assert.ok(
      legacyCitylessMatchCards.error,
      'The city-less sports partner-card RPC must be denied to authenticated clients',
    );

    const cityScopedMatchCards = await accountA.rpc('get_match_cards', {
      limit_count: 10,
      city_filter: '__iskra_ci_no_such_city__',
    });
    ensureNoError(cityScopedMatchCards.error, 'Call city-scoped sports partner-card RPC');
    assert.deepEqual(
      cityScopedMatchCards.data ?? [],
      [],
      'The city-scoped sports partner-card RPC must honour its explicit city filter',
    );

    // The legacy one-argument recommendations RPC has no city constraint.
    const legacyCitylessRecommendations = await accountA.rpc('list_recommended', {
      limit_count: 10,
    });
    assert.ok(
      legacyCitylessRecommendations.error,
      'The city-less recommendations RPC must be denied to authenticated clients',
    );

    const cityScopedRecommendations = await accountA.rpc('list_recommended', {
      limit_count: 10,
      city_filter: '__iskra_ci_no_such_city__',
    });
    ensureNoError(cityScopedRecommendations.error, 'Call city-scoped recommendations RPC');
    assert.deepEqual(
      cityScopedRecommendations.data ?? [],
      [],
      'The city-scoped recommendations RPC must honour its explicit city filter',
    );

    const profileB = await accountB.rpc('get_profile_visible', { target_id: userB.id });
    ensureNoError(profileB.error, 'Load Account B privacy settings');
    originalDmPrivacy = profileB.data?.dm_privacy ?? 'all';
    originalHiddenFromMatch = profileB.data?.hidden_from_match ?? false;

    const profileA = await accountA.rpc('get_profile_visible', { target_id: userA.id });
    ensureNoError(profileA.error, 'Load Account A city');
    const cityA = profileA.data?.city?.trim() || 'Москва';
    originalCityB = profileB.data?.city?.trim() || 'Москва';
    const otherCity = `__iskra_other_city_${randomUUID().slice(0, 8)}`;

    const setAccountBCity = await accountB
      .from('profiles')
      .update({ city: otherCity })
      .eq('id', userB.id);
    ensureNoError(setAccountBCity.error, 'Set Account B test city');

    const [publicGroupA, publicGroupB] = await Promise.all([
      accountA.rpc('create_sport_community', {
        p_name: `City scope A ${randomUUID().slice(0, 8)}`,
        p_description: 'Temporary city-scope integration fixture',
        p_is_public: true,
        p_sport_key: 'volleyball',
        p_city: cityA,
      }),
      accountB.rpc('create_sport_community', {
        p_name: `City scope B ${randomUUID().slice(0, 8)}`,
        p_description: 'Temporary city-scope integration fixture',
        p_is_public: true,
        p_sport_key: 'volleyball',
        p_city: otherCity,
      }),
    ]);
    ensureNoError(publicGroupA.error, 'Create Account A public sport community');
    ensureNoError(publicGroupB.error, 'Create Account B public sport community');
    publicGroupAId = publicGroupA.data?.id ?? publicGroupA.data?.[0]?.id;
    publicGroupBId = publicGroupB.data?.id ?? publicGroupB.data?.[0]?.id;
    assert.ok(publicGroupAId, 'Account A sport community fixture must be created');
    assert.ok(publicGroupBId, 'Account B sport community fixture must be created');

    const blankCityCommunitySearch = await accountA.rpc('search_sport_communities', {
      p_query: '',
      p_limit: 50,
      p_city: null,
      p_sport_key: null,
    });
    ensureNoError(blankCityCommunitySearch.error, 'Search public sport communities with an omitted city');
    const blankCityCommunityIds = (blankCityCommunitySearch.data ?? []).map((group) => group.id);
    assert.ok(
      blankCityCommunityIds.includes(publicGroupAId),
      'A blank city filter must default to the caller city and include same-city groups',
    );
    assert.ok(
      !blankCityCommunityIds.includes(publicGroupBId),
      'A blank city filter must never expose public groups from another city',
    );

    const hideBFromMatch = await accountB
      .from('profiles')
      .update({ hidden_from_match: true, dm_privacy: 'all' })
      .eq('id', userB.id);
    ensureNoError(hideBFromMatch.error, 'Set Account B Match privacy');

    const hiddenSwipe = await accountA.rpc('record_swipe', {
      p_target_id: userB.id,
      p_action: 'like',
    });
    assert.ok(hiddenSwipe.error, 'Match RPC must reject a hidden profile');

    const restoreMatchVisibility = await accountB
      .from('profiles')
      .update({ hidden_from_match: originalHiddenFromMatch, dm_privacy: 'all' })
      .eq('id', userB.id);
    ensureNoError(restoreMatchVisibility.error, 'Restore Account B Match privacy');

    const firstLike = await accountA.rpc('record_swipe', {
      p_target_id: userB.id,
      p_action: 'like',
    });
    ensureNoError(firstLike.error, 'Account A likes Account B');
    assert.equal(firstLike.data?.matched, false, 'A one-sided like must not create a mutual Match');

    const reciprocalLike = await accountB.rpc('record_swipe', {
      p_target_id: userA.id,
      p_action: 'like',
    });
    ensureNoError(reciprocalLike.error, 'Account B reciprocates the Match');
    assert.equal(reciprocalLike.data?.matched, true, 'A reciprocal like must create a mutual Match');
    const mutualMatchId = reciprocalLike.data?.match_id;
    assert.ok(typeof mutualMatchId === 'string' && mutualMatchId, 'The mutual Match must return its ID');

    const [matchesForA, matchesForB] = await Promise.all([
      accountA.rpc('list_my_matches'),
      accountB.rpc('list_my_matches'),
    ]);
    ensureNoError(matchesForA.error, 'List Match results for Account A');
    ensureNoError(matchesForB.error, 'List Match results for Account B');
    assert.ok(
      (matchesForA.data ?? []).some((item) => item.id === userB.id && item.match_id === mutualMatchId),
      'Account A must see Account B in the mutual Match list',
    );
    assert.ok(
      (matchesForB.data ?? []).some((item) => item.id === userA.id && item.match_id === mutualMatchId),
      'Account B must see Account A in the mutual Match list',
    );

    const [activityForA, activityForB] = await Promise.all([
      accountA.rpc('list_my_activity_notifications', { p_limit: 100, p_category: 'matches' }),
      accountB.rpc('list_my_activity_notifications', { p_limit: 100, p_category: 'matches' }),
    ]);
    ensureNoError(activityForA.error, 'Load Match activity for Account A');
    ensureNoError(activityForB.error, 'Load Match activity for Account B');
    assert.ok(
      (activityForA.data ?? []).some(
        (item) => item.kind === 'mutual_sports_match' && item.entity_id === userB.id,
      ),
      'Account A must receive a private Activity notification about the mutual Match',
    );
    assert.ok(
      (activityForB.data ?? []).some(
        (item) => item.kind === 'mutual_sports_match' && item.entity_id === userA.id,
      ),
      'Account B must receive a private Activity notification about the mutual Match',
    );

    const groupName = `Integration ${randomUUID().slice(0, 8)}`;
    const createdGroup = await accountA.rpc('create_group', {
      p_name: groupName,
      p_description: 'Temporary automated integration test',
      p_is_public: false,
    });
    ensureNoError(createdGroup.error, 'Create private group');
    groupId = createdGroup.data?.id ?? createdGroup.data?.[0]?.id;
    assert.ok(groupId, 'create_group must return a group ID');

    const publicMemberHelper = await accountA.rpc('is_group_member', { gid: groupId });
    assert.ok(publicMemberHelper.error, 'Internal membership helper must not be callable as a public RPC');
    const publicAdminHelper = await accountA.rpc('is_group_admin', { gid: groupId });
    assert.ok(publicAdminHelper.error, 'Internal admin helper must not be callable as a public RPC');

    const bypassJoin = await accountB.rpc('join_group', { p_group_id: groupId });
    assert.ok(bypassJoin.error, 'A non-invited account must not join a private group');

    const invitation = await accountA.rpc('create_group_invitation', {
      p_group_id: groupId,
      p_invitee_id: userB.id,
    });
    ensureNoError(invitation.error, 'Create group invitation');
    assert.ok(invitation.data, 'Invitation RPC must return an invitation ID');

    const listedInvitations = await accountB.rpc('list_my_invitations');
    ensureNoError(listedInvitations.error, 'List invitations for Account B');
    assert.ok(
      (listedInvitations.data ?? []).some((item) => item.id === invitation.data),
      'Invitee must see the pending invitation',
    );

    const accepted = await accountB.rpc('accept_group_invitation', {
      p_invitation_id: invitation.data,
    });
    ensureNoError(accepted.error, 'Accept private group invitation');

    const membership = await accountB
      .from('group_members')
      .select('group_id,user_id')
      .eq('group_id', groupId)
      .eq('user_id', userB.id)
      .maybeSingle();
    ensureNoError(membership.error, 'Read accepted group membership');
    assert.ok(membership.data, 'Invitee must become a group member after accepting');

    // Verify that the application’s column-scoped role update works with
    // PostgREST RETURNING and confirms the affected membership row.
    const promoteGroupMember = await accountA
      .from('group_members')
      .update({ is_admin: true })
      .eq('group_id', groupId)
      .eq('user_id', userB.id)
      .select('user_id')
      .maybeSingle();
    ensureNoError(promoteGroupMember.error, 'Promote group member');
    assert.equal(promoteGroupMember.data?.user_id, userB.id);

    const demoteGroupMember = await accountA
      .from('group_members')
      .update({ is_admin: false })
      .eq('group_id', groupId)
      .eq('user_id', userB.id)
      .select('user_id')
      .maybeSingle();
    ensureNoError(demoteGroupMember.error, 'Demote group member');
    assert.equal(demoteGroupMember.data?.user_id, userB.id);

    const groupClientMessageId = randomUUID();
    const groupMessagePayload = {
      group_id: groupId,
      sender_id: userB.id,
      body: 'Волейбол тренировка в субботу',
      client_message_id: groupClientMessageId,
    };
    const groupMessage = await accountB
      .from('group_messages')
      .insert(groupMessagePayload)
      .select('id,body,client_message_id')
      .single();
    ensureNoError(groupMessage.error, 'Send group message after joining');
    assert.equal(groupMessage.data.body, groupMessagePayload.body);
    assert.equal(groupMessage.data.client_message_id, groupClientMessageId);

    const groupReplay = await accountB
      .from('group_messages')
      .insert(groupMessagePayload)
      .select('id')
      .maybeSingle();
    assert.equal(groupReplay.error?.code, '23505', 'Repeated group-message key must not insert a second message');

    const groupReconciled = await accountB
      .from('group_messages')
      .select('id,body')
      .eq('group_id', groupId)
      .eq('sender_id', userB.id)
      .eq('client_message_id', groupClientMessageId)
      .maybeSingle();
    ensureNoError(groupReconciled.error, 'Reconcile repeated group-message send');
    assert.equal(groupReconciled.data?.id, groupMessage.data.id);
    assert.equal(groupReconciled.data?.body, groupMessagePayload.body);

    const groupDuplicateCount = await accountB
      .from('group_messages')
      .select('id', { count: 'exact', head: true })
      .eq('group_id', groupId)
      .eq('sender_id', userB.id)
      .eq('client_message_id', groupClientMessageId);
    ensureNoError(groupDuplicateCount.error, 'Count rows for the group idempotency key');
    assert.equal(groupDuplicateCount.count, 1, 'One group send must create exactly one row');

    const groupMismatchedReplay = await accountB
      .from('group_messages')
      .insert({ ...groupMessagePayload, body: 'different group message body' })
      .select('id')
      .maybeSingle();
    assert.equal(groupMismatchedReplay.error?.code, '23505', 'The same group key cannot create a different body');

    const persistedGroupMessage = await accountA
      .from('group_messages')
      .select('id,body')
      .eq('id', groupMessage.data.id)
      .single();
    ensureNoError(persistedGroupMessage.error, 'Reload group message history');
    assert.equal(persistedGroupMessage.data.body, groupMessagePayload.body);

    // Search must find the signed-in user's current group history.
    const groupHistorySearch = await accountA.rpc('search_my_messages', {
      p_query: 'волейбол',
      p_scope: 'group',
      p_limit: 20,
    });
    ensureNoError(groupHistorySearch.error, 'Search current group message history');
    assert.ok(
      (groupHistorySearch.data ?? []).some(
        (item) => item.message_id === groupMessage.data.id && item.group_id === groupId,
      ),
      'Group search must return a user-authored message from a group the account belongs to',
    );

    // A group conversation appears as one synthetic Activity row, not one row per message.
    const groupActivityBeforeRead = await accountA.rpc('list_my_activity_notifications', {
      p_limit: 100,
      p_category: 'communities',
    });
    ensureNoError(groupActivityBeforeRead.error, 'Load community activity before reading the group message');
    const unreadGroupActivity = (groupActivityBeforeRead.data ?? []).find(
      (item) => item.kind === 'group_message_conversation' && item.entity_id === groupId,
    );
    assert.ok(unreadGroupActivity, 'Unread group messages must appear in the Activity center');
    assert.equal(Number(unreadGroupActivity.unread_count), 1, 'Group Activity row must aggregate the unread message count');

    const markGroupActivityRead = await accountA.rpc('mark_my_activity_notification_read', {
      p_notification_id: unreadGroupActivity.notification_id,
      p_kind: unreadGroupActivity.kind,
    });
    ensureNoError(markGroupActivityRead.error, 'Mark group Activity row as read');

    const groupActivityAfterRead = await accountA.rpc('list_my_activity_notifications', {
      p_limit: 100,
      p_category: 'communities',
    });
    ensureNoError(groupActivityAfterRead.error, 'Reload community activity after reading the group message');
    assert.equal(
      (groupActivityAfterRead.data ?? []).filter(
        (item) => item.kind === 'group_message_conversation' && item.entity_id === groupId,
      ).length,
      0,
      'A group conversation must leave unread Activity after its messages are marked read',
    );

    // Incoming direct messages must appear as an unread conversation and be searchable.
    const incomingSearchMessage = await accountB
      .from('direct_messages')
      .insert({
        sender_id: userB.id,
        recipient_id: userA.id,
        body: 'Волейбол личная тренировка поиск',
      })
      .select('id,body')
      .single();
    ensureNoError(incomingSearchMessage.error, 'Send searchable direct message from Account B to Account A');

    const directHistorySearch = await accountA.rpc('search_my_messages', {
      p_query: 'волейбол',
      p_scope: 'direct',
      p_limit: 20,
    });
    ensureNoError(directHistorySearch.error, 'Search direct message history');
    assert.ok(
      (directHistorySearch.data ?? []).some(
        (item) => item.message_id === incomingSearchMessage.data.id
          && item.other_user_id === userB.id
          && item.message_type === 'direct',
      ),
      'Direct search must include a searchable incoming message from the conversation peer',
    );

    const dmActivityBeforeRead = await accountA.rpc('list_my_activity_notifications', {
      p_limit: 100,
      p_category: 'messages',
    });
    ensureNoError(dmActivityBeforeRead.error, 'Load unread direct-message Activity');
    const unreadDmActivity = (dmActivityBeforeRead.data ?? []).find(
      (item) => item.kind === 'message_conversation' && item.actor_id === userB.id,
    );
    assert.ok(unreadDmActivity, 'Incoming direct messages must appear in Activity');
    assert.equal(Number(unreadDmActivity.unread_count), 1, 'Direct-message Activity row must aggregate unread messages');

    const markDmActivityRead = await accountA.rpc('mark_my_activity_notification_read', {
      p_notification_id: unreadDmActivity.notification_id,
      p_kind: unreadDmActivity.kind,
    });
    ensureNoError(markDmActivityRead.error, 'Mark direct-message Activity row as read');

    const dmActivityAfterRead = await accountA.rpc('list_my_activity_notifications', {
      p_limit: 100,
      p_category: 'messages',
    });
    ensureNoError(dmActivityAfterRead.error, 'Reload direct-message Activity after reading');
    assert.equal(
      (dmActivityAfterRead.data ?? []).filter(
        (item) => item.kind === 'message_conversation' && item.actor_id === userB.id,
      ).length,
      0,
      'A direct conversation must leave unread Activity after messages are marked read',
    );

    // An admin can remove a regular member. The affected row must be returned,
    // a system event must be recorded, and the removed account must lose chat access.
    const removedMember = await accountA
      .from('group_members')
      .delete()
      .eq('group_id', groupId)
      .eq('user_id', userB.id)
      .select('user_id')
      .maybeSingle();
    ensureNoError(removedMember.error, 'Remove group member');
    assert.equal(removedMember.data?.user_id, userB.id);

    const removalEvent = await accountA
      .from('group_messages')
      .select('id,message_type')
      .eq('group_id', groupId)
      .eq('message_type', 'system')
      .maybeSingle();
    ensureNoError(removalEvent.error, 'Read group member removal event');
    assert.equal(removalEvent.data?.message_type, 'system');

    const removedMemberHistory = await accountB
      .from('group_messages')
      .select('id')
      .eq('group_id', groupId);
    ensureNoError(removedMemberHistory.error, 'Check removed member chat visibility');
    assert.equal(removedMemberHistory.data?.length ?? 0, 0, 'Removed member must lose group history access');

    const removedMemberSend = await accountB
      .from('group_messages')
      .insert({
        group_id: groupId,
        sender_id: userB.id,
        body: 'must be denied after removal',
        client_message_id: randomUUID(),
      })
      .select('id')
      .maybeSingle();
    assert.ok(removedMemberSend.error, 'A removed member must not send into the group');

    // A removed member can rejoin only after a fresh invitation and acceptance.
    const reinvitation = await accountA.rpc('create_group_invitation', {
      p_group_id: groupId,
      p_invitee_id: userB.id,
    });
    ensureNoError(reinvitation.error, 'Create a fresh invitation after member removal');
    assert.ok(reinvitation.data, 'A fresh invitation must be created after the previous one was accepted');

    const reaccepted = await accountB.rpc('accept_group_invitation', {
      p_invitation_id: reinvitation.data,
    });
    ensureNoError(reaccepted.error, 'Accept fresh group invitation');

    const rejoinedMembership = await accountB
      .from('group_members')
      .select('group_id,user_id')
      .eq('group_id', groupId)
      .eq('user_id', userB.id)
      .maybeSingle();
    ensureNoError(rejoinedMembership.error, 'Read membership after rejoining');
    assert.ok(rejoinedMembership.data, 'Re-invited member must regain group membership');

    // When the creator leaves, the remaining member must become the new
    // administrator and creator in the same transaction.
    const creatorLeave = await accountA.rpc('leave_group', { p_group_id: groupId });
    ensureNoError(creatorLeave.error, 'Creator leaves group with a remaining member');
    groupOwnerClient = accountB;

    const formerCreatorMembership = await accountA
      .from('group_members')
      .select('user_id')
      .eq('group_id', groupId)
      .eq('user_id', userA.id)
      .maybeSingle();
    ensureNoError(formerCreatorMembership.error, 'Verify former creator membership is gone');
    assert.equal(formerCreatorMembership.data, null, 'Former creator must be removed after leaving');

    const formerMemberGroupSearch = await accountA.rpc('search_my_messages', {
      p_query: 'волейбол',
      p_scope: 'group',
      p_limit: 20,
    });
    ensureNoError(formerMemberGroupSearch.error, 'Search after leaving a group');
    assert.ok(
      !(formerMemberGroupSearch.data ?? []).some((item) => item.message_id === groupMessage.data.id),
      'A former group member must lose the ability to search the old group history',
    );

    const successorMembership = await accountB
      .from('group_members')
      .select('is_admin')
      .eq('group_id', groupId)
      .eq('user_id', userB.id)
      .single();
    ensureNoError(successorMembership.error, 'Verify successor administrator');
    assert.equal(successorMembership.data.is_admin, true, 'Remaining member must become administrator');

    const transferredGroup = await accountB
      .from('groups')
      .select('id,created_by')
      .eq('id', groupId)
      .maybeSingle();
    ensureNoError(transferredGroup.error, 'Verify creator ownership transfer');
    assert.equal(transferredGroup.data?.created_by, userB.id, 'Group creator must transfer to the remaining member');

    const formerCreatorSend = await accountA
      .from('group_messages')
      .insert({
        group_id: groupId,
        sender_id: userA.id,
        body: 'must be denied after creator exit',
        client_message_id: randomUUID(),
      })
      .select('id')
      .maybeSingle();
    assert.ok(formerCreatorSend.error, 'Former creator must lose group chat write access');

    const successorSend = await accountB
      .from('group_messages')
      .insert({
        group_id: groupId,
        sender_id: userB.id,
        body: 'message after creator succession',
        client_message_id: randomUUID(),
      })
      .select('id')
      .single();
    ensureNoError(successorSend.error, 'Successor continues group chat after creator exit');

    const clientMessageId = randomUUID();
    const directMessagePayload = {
      sender_id: userA.id,
      recipient_id: userB.id,
      body: 'Волейбол личное сообщение автора',
      client_message_id: clientMessageId,
    };
    const dm = await accountA
      .from('direct_messages')
      .insert(directMessagePayload)
      .select('id,body,deleted_at,client_message_id')
      .single();
    ensureNoError(dm.error, 'Send direct message');
    assert.equal(dm.data.client_message_id, clientMessageId);

    const outgoingHistorySearch = await accountA.rpc('search_my_messages', {
      p_query: 'волейбол',
      p_scope: 'direct',
      p_limit: 20,
    });
    ensureNoError(outgoingHistorySearch.error, 'Search a direct message sent by the current account');
    assert.ok(
      (outgoingHistorySearch.data ?? []).some(
        (item) => item.message_id === dm.data.id
          && item.sender_id === userA.id
          && item.other_user_id === userB.id,
      ),
      'Direct search must include a searchable outgoing message from the current user',
    );

    // Replaying the same logical send with the same idempotency key must be
    // rejected by the unique constraint, then reconciled to the original row.
    const replay = await accountA
      .from('direct_messages')
      .insert(directMessagePayload)
      .select('id')
      .maybeSingle();
    assert.equal(replay.error?.code, '23505', 'Repeated idempotency key must not insert a second message');

    const reconciled = await accountA
      .from('direct_messages')
      .select('id,body,recipient_id')
      .eq('sender_id', userA.id)
      .eq('client_message_id', clientMessageId)
      .maybeSingle();
    ensureNoError(reconciled.error, 'Reconcile the repeated direct-message send');
    assert.equal(reconciled.data?.id, dm.data.id, 'Retry must resolve to the original message row');
    assert.equal(reconciled.data?.body, directMessagePayload.body);
    assert.equal(reconciled.data?.recipient_id, userB.id);

    const duplicateCount = await accountA
      .from('direct_messages')
      .select('id', { count: 'exact', head: true })
      .eq('sender_id', userA.id)
      .eq('client_message_id', clientMessageId);
    ensureNoError(duplicateCount.error, 'Count rows for the idempotency key');
    assert.equal(duplicateCount.count, 1, 'One logical send must create exactly one row');

    const mismatchedReplay = await accountA
      .from('direct_messages')
      .insert({ ...directMessagePayload, body: 'different message body' })
      .select('id')
      .maybeSingle();
    assert.equal(mismatchedReplay.error?.code, '23505', 'The same idempotency key cannot create a different body');

    const changeIdempotencyKey = await accountA
      .from('direct_messages')
      .update({ client_message_id: randomUUID() })
      .eq('id', dm.data.id);
    assert.ok(changeIdempotencyKey.error, 'A persisted message idempotency key must be immutable');

    const readReceipt = await accountB
      .from('direct_messages')
      .update({ read_at: new Date().toISOString() })
      .eq('id', dm.data.id)
      .is('read_at', null);
    ensureNoError(readReceipt.error, 'Recipient marks direct message as read');
    const readReceiptVisible = await accountA
      .from('direct_messages')
      .select('read_at')
      .eq('id', dm.data.id)
      .single();
    ensureNoError(readReceiptVisible.error, 'Sender reads receipt');
    assert.ok(readReceiptVisible.data.read_at, 'Recipient read receipt must persist');

    const editAttempt = await accountA
      .from('direct_messages')
      .update({ body: 'tampered integration message' })
      .eq('id', dm.data.id);
    assert.ok(editAttempt.error, 'Sender must not edit a sent message');

    const softDelete = await accountA
      .from('direct_messages')
      .update({ body: '', deleted_at: new Date().toISOString() })
      .eq('id', dm.data.id);
    ensureNoError(softDelete.error, 'Sender may soft-delete a message once');

    const deletedHistorySearch = await accountA.rpc('search_my_messages', {
      p_query: 'волейбол',
      p_scope: 'direct',
      p_limit: 20,
    });
    ensureNoError(deletedHistorySearch.error, 'Search after soft-deleting a direct message');
    assert.ok(
      !(deletedHistorySearch.data ?? []).some((item) => item.message_id === dm.data.id),
      'A soft-deleted direct message must no longer appear in message history search',
    );

    const restoreAttempt = await accountA
      .from('direct_messages')
      .update({ body: 'restored integration message', deleted_at: null })
      .eq('id', dm.data.id);
    assert.ok(restoreAttempt.error, 'Sender must not restore a deleted message');

    const hardDelete = await accountA
      .from('direct_messages')
      .delete()
      .eq('id', dm.data.id);
    assert.ok(hardDelete.error, 'Client must not physically delete a DM row');

    const conversationBeforeBlock = await accountA.rpc('list_conversations');
    ensureNoError(conversationBeforeBlock.error, 'List conversations before block');
    assert.ok(
      (conversationBeforeBlock.data ?? []).some((item) => item.other_user_id === userB.id),
      'Conversation must be visible before the block is created',
    );

    const block = await accountA
      .from('blocks')
      .insert({ blocker_id: userA.id, blocked_id: userB.id });
    ensureNoError(block.error, 'Block Account B');
    blockCreated = true;

    const ownBlockList = await accountA.rpc('list_my_blocked_users');
    ensureNoError(ownBlockList.error, 'List blocked users for Account A');
    assert.ok(
      (ownBlockList.data ?? []).some((item) => item.id === userB.id && typeof item.nickname === 'string'),
      'Account A must see the nickname for the account it blocked',
    );

    const otherBlockList = await accountB.rpc('list_my_blocked_users');
    ensureNoError(otherBlockList.error, 'List blocked users for Account B');
    assert.ok(
      !(otherBlockList.data ?? []).some((item) => item.id === userA.id),
      'Account B must not see a block record created by Account A',
    );

    const conversationAfterBlock = await accountA.rpc('list_conversations');
    ensureNoError(conversationAfterBlock.error, 'List conversations after block');
    assert.ok(
      !(conversationAfterBlock.data ?? []).some((item) => item.other_user_id === userB.id),
      'Blocked peer must disappear from the blocker conversation list',
    );

    const blockedConversationForB = await accountB.rpc('list_conversations');
    ensureNoError(blockedConversationForB.error, 'List conversations for blocked account');
    assert.ok(
      !(blockedConversationForB.data ?? []).some((item) => item.other_user_id === userA.id),
      'Blocked peer must disappear from the blocked account conversation list',
    );

    const blockedSend = await accountA
      .from('direct_messages')
      .insert({ sender_id: userA.id, recipient_id: userB.id, body: 'must be denied' });
    assert.ok(blockedSend.error, 'A blocked peer must not receive new DMs');

    const blockedSendReverse = await accountB
      .from('direct_messages')
      .insert({ sender_id: userB.id, recipient_id: userA.id, body: 'must also be denied' });
    assert.ok(blockedSendReverse.error, 'The blocked account must not send new DMs either');

    const blockedHistorySearchA = await accountA.rpc('search_my_messages', {
      p_query: 'волейбол',
      p_scope: 'direct',
      p_limit: 20,
    });
    ensureNoError(blockedHistorySearchA.error, 'Search direct history after blocking the peer');
    assert.ok(
      !(blockedHistorySearchA.data ?? []).some((item) => item.other_user_id === userB.id),
      'Direct-message search must hide conversations when the current user blocked the peer',
    );

    const blockedHistorySearchB = await accountB.rpc('search_my_messages', {
      p_query: 'волейбол',
      p_scope: 'direct',
      p_limit: 20,
    });
    ensureNoError(blockedHistorySearchB.error, 'Search direct history as the blocked peer');
    assert.ok(
      !(blockedHistorySearchB.data ?? []).some((item) => item.other_user_id === userA.id),
      'Direct-message search must also hide conversations when the current user is blocked by the peer',
    );

    const matchesAfterBlockA = await accountA.rpc('list_my_matches');
    ensureNoError(matchesAfterBlockA.error, 'Reload Match list for the blocker');
    assert.ok(
      !(matchesAfterBlockA.data ?? []).some((item) => item.id === userB.id),
      'An existing Match must disappear from the blocker’s list after blocking the peer',
    );

    const matchesAfterBlockB = await accountB.rpc('list_my_matches');
    ensureNoError(matchesAfterBlockB.error, 'Reload Match list for the blocked account');
    assert.ok(
      !(matchesAfterBlockB.data ?? []).some((item) => item.id === userA.id),
      'An existing Match must also disappear from the blocked account’s list',
    );

    const swipeAfterBlockA = await accountA.rpc('record_swipe', {
      p_target_id: userB.id,
      p_action: 'like',
    });
    assert.ok(swipeAfterBlockA.error, 'A blocked user must not create or renew a Match swipe');

    const swipeAfterBlockB = await accountB.rpc('record_swipe', {
      p_target_id: userA.id,
      p_action: 'like',
    });
    assert.ok(swipeAfterBlockB.error, 'The blocked account must not create or renew a Match swipe');
  } finally {
    if (userA && userB && blockCreated) {
      await accountA
        .from('blocks')
        .delete()
        .eq('blocker_id', userA.id)
        .eq('blocked_id', userB.id);
    }

    if (groupId && groupOwnerClient) {
      // The test may have transferred ownership to Account B. Delete through
      // the currently verified owner so every scenario is cleaned up.
      await groupOwnerClient.from('groups').delete().eq('id', groupId);
    }

    if (publicGroupAId) {
      await accountA.from('groups').delete().eq('id', publicGroupAId);
    }
    if (publicGroupBId) {
      await accountB.from('groups').delete().eq('id', publicGroupBId);
    }

    if (userB && originalHiddenFromMatch !== undefined) {
      await accountB
        .from('profiles')
        .update({
          hidden_from_match: originalHiddenFromMatch,
          dm_privacy: originalDmPrivacy ?? 'all',
          ...(originalCityB !== undefined ? { city: originalCityB } : {}),
        })
        .eq('id', userB.id);
    }

    await Promise.all([
      accountA.auth.signOut({ scope: 'local' }),
      accountB.auth.signOut({ scope: 'local' }),
    ]);
  }
});
