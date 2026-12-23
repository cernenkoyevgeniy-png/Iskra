import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { createClient } from '@supabase/supabase-js';
import { getIntegrationConfig } from '../../src/lib/integrationConfig.js';

function withTimeout(promise, timeoutMs, message) {
  let timer;
  return Promise.race([
    promise,
    new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error(message)), timeoutMs);
    }),
  ]).finally(() => clearTimeout(timer));
}

function subscribeToInsert(client, table, filter) {
  let resolveReady;
  let rejectReady;
  let resolveEvent;
  const ready = new Promise((resolve, reject) => {
    resolveReady = resolve;
    rejectReady = reject;
  });
  const event = new Promise((resolve) => {
    resolveEvent = resolve;
  });
  const channel = client
    .channel(`integration-${table}-${randomUUID()}`)
    .on(
      'postgres_changes',
      { event: 'INSERT', schema: 'public', table, filter },
      (payload) => resolveEvent(payload.new),
    )
    .subscribe((status) => {
      if (status === 'SUBSCRIBED') resolveReady();
      if (['CHANNEL_ERROR', 'TIMED_OUT', 'CLOSED'].includes(status)) {
        rejectReady(new Error(`Realtime subscription for ${table} failed: ${status}`));
      }
    });

  return {
    ready: withTimeout(ready, 10000, `Realtime subscription for ${table} timed out`),
    waitForEvent: () => withTimeout(event, 10000, `Realtime INSERT for ${table} was not received`),
    close: () => client.removeChannel(channel),
  };
}

const integrationConfig = getIntegrationConfig(process.env);
const skipReason =
  'Integration tests are opt-in. Configure two disposable accounts and the isolated Iskra staging project; see docs/INTEGRATION_TESTS.md.';

test('opted-in integration configuration must be complete and restricted to staging', {
  skip: integrationConfig.enabled ? false : skipReason,
}, () => {
  assert.equal(integrationConfig.valid, true, integrationConfig.error);
});

test('Supabase two-account integration: groups, DMs, realtime, privacy and block filtering', {
  skip: !integrationConfig.enabled
    ? skipReason
    : !integrationConfig.valid
      ? 'Integration configuration failed validation; see the preceding test.'
      : false,
}, async () => {
  const { url, anonKey, emailA, passwordA, emailB, passwordB } = integrationConfig.credentials;
  const makeClient = () =>
    createClient(url, anonKey, {
      auth: {
        autoRefreshToken: false,
        persistSession: false,
        detectSessionInUrl: false,
      },
    });

  const accountA = makeClient();
  const accountB = makeClient();
  let userA;
  let userB;
  let groupId;
  let blockCreated = false;
  let originalDmPrivacy;
  let originalHiddenFromMatch;
  const realtimeSubscriptions = [];

  const ensureNoError = (error, context) => {
    assert.equal(error, null, `${context}: ${error?.message ?? 'unexpected error'}`);
  };

  try {
    const [signInA, signInB] = await Promise.all([
      accountA.auth.signInWithPassword({ email: emailA, password: passwordA }),
      accountB.auth.signInWithPassword({ email: emailB, password: passwordB }),
    ]);
    ensureNoError(signInA.error, 'Account A sign-in');
    ensureNoError(signInB.error, 'Account B sign-in');
    userA = signInA.data.user;
    userB = signInB.data.user;
    assert.ok(userA?.id, 'Account A must be authenticated');
    assert.ok(userB?.id, 'Account B must be authenticated');
    assert.notEqual(userA.id, userB.id, 'Integration accounts must be different users');

    const profileB = await accountB.rpc('get_profile_visible', { target_id: userB.id });
    ensureNoError(profileB.error, 'Load Account B privacy settings');
    assert.ok(profileB.data?.nickname, 'Account B profile must be readable by its owner');
    assert.equal(profileB.data?.school ?? null, null, 'Profile RPC must not return school data');
    assert.equal(profileB.data?.grade ?? null, null, 'Profile RPC must not return grade data');
    assert.equal(profileB.data?.show_school ?? false, false, 'School visibility must stay disabled');

    const rawSchoolRead = await accountA
      .from('profiles')
      .select('school,grade,show_school')
      .eq('id', userB.id)
      .maybeSingle();
    assert.ok(rawSchoolRead.error, 'Authenticated clients must not SELECT school fields directly');

    const schoolWriteAttempt = await accountB
      .from('profiles')
      .update({ school: 'privacy-test-value', grade: 'privacy-test-value', show_school: true })
      .eq('id', userB.id);
    assert.ok(schoolWriteAttempt.error, 'Authenticated clients must not write school fields');

    const privateConsentRead = await accountA
      .schema('private')
      .from('personal_data_consents')
      .select('user_id')
      .eq('user_id', userB.id)
      .maybeSingle();
    assert.ok(privateConsentRead.error, 'Consent records must not be directly readable by authenticated clients');

    originalDmPrivacy = profileB.data?.dm_privacy ?? 'all';
    originalHiddenFromMatch = profileB.data?.hidden_from_match ?? false;

    const publicSearch = await accountA.rpc('search_profiles', {
      nick_query: profileB.data.nickname,
      interest_filter: null,
      limit_count: 20,
    });
    ensureNoError(publicSearch.error, 'Search profile by nickname');
    const publicProfile = (publicSearch.data ?? []).find((item) => item.id === userB.id);
    assert.ok(publicProfile, 'Account B must appear in nickname search while visible');
    assert.equal(publicProfile.school ?? null, null, 'Search RPC must not return school data');
    assert.equal(publicProfile.grade ?? null, null, 'Search RPC must not return grade data');
    assert.equal(publicProfile.show_school ?? false, false, 'Search RPC must keep school visibility disabled');

    const legacySchoolSearch = await accountA.rpc('search_by_school', {
      school_query: 'not-a-real-school',
      grade_query: '0',
      limit_count: 10,
    });
    assert.ok(legacySchoolSearch.error, 'Legacy school search RPC must not be callable by authenticated clients');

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

    const groupName = `Integration ${randomUUID().slice(0, 8)}`;
    const createdGroup = await accountA.rpc('create_group', {
      p_name: groupName,
      p_description: 'Temporary automated integration test',
      p_is_public: false,
    });
    ensureNoError(createdGroup.error, 'Create private group');
    groupId = createdGroup.data?.id ?? createdGroup.data?.[0]?.id;
    assert.ok(groupId, 'create_group must return a group ID');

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

    const memberRoster = await accountA
      .from('group_members')
      .select('group_id, user_id, is_admin, joined_at, profiles!group_members_profile_id_fkey(nickname, avatar_url)')
      .eq('group_id', groupId)
      .order('joined_at', { ascending: true });
    ensureNoError(memberRoster.error, 'Load group member profiles through the profile foreign key');
    const joinedProfile = (memberRoster.data ?? []).find((member) => member.user_id === userB.id);
    assert.ok(joinedProfile, 'Group member roster must include Account B');
    assert.equal(joinedProfile.profiles?.nickname, profileB.data.nickname);

    const groupRealtime = subscribeToInsert(
      accountA,
      'group_messages',
      `group_id=eq.${groupId}`,
    );
    realtimeSubscriptions.push(groupRealtime);
    await groupRealtime.ready;

    const groupMessage = await accountB
      .from('group_messages')
      .insert({ group_id: groupId, sender_id: userB.id, body: 'integration group message' })
      .select('id,body')
      .single();
    ensureNoError(groupMessage.error, 'Send group message after joining');
    assert.equal(groupMessage.data.body, 'integration group message');
    const receivedGroupMessage = await groupRealtime.waitForEvent();
    assert.equal(receivedGroupMessage.id, groupMessage.data.id, 'Account A must receive the group message through Realtime');

    const dmRealtime = subscribeToInsert(
      accountB,
      'direct_messages',
      `recipient_id=eq.${userB.id}`,
    );
    realtimeSubscriptions.push(dmRealtime);
    await dmRealtime.ready;

    const dm = await accountA
      .from('direct_messages')
      .insert({ sender_id: userA.id, recipient_id: userB.id, body: 'integration direct message' })
      .select('id,body,deleted_at')
      .single();
    ensureNoError(dm.error, 'Send direct message');
    const receivedDm = await dmRealtime.waitForEvent();
    assert.equal(receivedDm.id, dm.data.id, 'Account B must receive the DM through Realtime');
    assert.equal(receivedDm.body, 'integration direct message');

    const senderCannotMarkOwnMessageRead = await accountA
      .from('direct_messages')
      .update({ read_at: new Date().toISOString() })
      .eq('id', dm.data.id);
    assert.ok(senderCannotMarkOwnMessageRead.error, 'Only the recipient may mark a DM as read');

    const markAsRead = await accountB
      .from('direct_messages')
      .update({ read_at: new Date().toISOString() })
      .eq('id', dm.data.id)
      .eq('recipient_id', userB.id)
      .is('read_at', null);
    ensureNoError(markAsRead.error, 'Recipient may mark a DM as read');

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

    const conversationAfterBlock = await accountA.rpc('list_conversations');
    ensureNoError(conversationAfterBlock.error, 'List conversations after block');
    assert.ok(
      !(conversationAfterBlock.data ?? []).some((item) => item.other_user_id === userB.id),
      'Blocked peer must disappear from the conversation list',
    );

    const blockedSend = await accountA
      .from('direct_messages')
      .insert({ sender_id: userA.id, recipient_id: userB.id, body: 'must be denied' });
    assert.ok(blockedSend.error, 'A blocked peer must not receive new DMs');
  } finally {
    if (userA && userB && blockCreated) {
      await accountA
        .from('blocks')
        .delete()
        .eq('blocker_id', userA.id)
        .eq('blocked_id', userB.id);
    }

    if (groupId && userA) {
      // The creator is the group administrator; deleting the temporary group
      // cascades its test invitation, members, messages and read receipts.
      await accountA.from('groups').delete().eq('id', groupId);
    }

    if (userB && originalHiddenFromMatch !== undefined) {
      await accountB
        .from('profiles')
        .update({
          hidden_from_match: originalHiddenFromMatch,
          dm_privacy: originalDmPrivacy ?? 'all',
        })
        .eq('id', userB.id);
    }

    await Promise.all(realtimeSubscriptions.map((subscription) => subscription.close()));
    await Promise.all([
      accountA.auth.signOut({ scope: 'local' }),
      accountB.auth.signOut({ scope: 'local' }),
    ]);
  }
});
