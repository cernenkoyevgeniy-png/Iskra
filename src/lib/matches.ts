import { supabase } from '@/lib/supabase';
import { LAUNCH_CITY } from '@/lib/types';
import { getEventConfirmationError } from '@/lib/eventRules.js';
import type { EventSubmissionInput, EventStatus } from '@/lib/events';

export type PublicMatch = {
  id: string;
  title: string;
  description: string;
  sport_key: string;
  starts_at: string;
  ends_at: string;
  organizer_name: string;
  venue_name: string;
  venue_area: string;
  capacity: number;
  registered_count: number;
  is_registered: boolean;
  city: string;
  comment_count: number;
};

export type MatchSubmission = {
  id: string;
  title: string;
  status: EventStatus;
  starts_at: string;
  ends_at: string;
  moderator_note: string | null;
  created_at: string;
};

export type MatchComment = {
  id: string;
  body: string;
  created_at: string;
  author_nickname: string;
  is_mine: boolean;
};

export async function listMatches(sportKey?: string): Promise<PublicMatch[]> {
  const { data, error } = await supabase.rpc('list_matches', {
    p_city: LAUNCH_CITY,
    p_sport_key: sportKey || null,
    p_limit: 50,
  });
  if (error) throw error;
  return (data ?? []) as PublicMatch[];
}

export async function submitMatch(input: EventSubmissionInput): Promise<string> {
  const confirmationError = getEventConfirmationError(input);
  if (confirmationError) throw new Error(confirmationError);

  const { data, error } = await supabase.rpc('create_match_submission', {
    p_title: input.title.trim(),
    p_description: input.description.trim(),
    p_sport_key: input.sportKey,
    p_starts_at: input.startsAt,
    p_ends_at: input.endsAt,
    p_organizer_name: input.organizerName.trim(),
    p_venue_name: input.venueName.trim(),
    p_venue_area: input.venueArea.trim(),
    p_capacity: input.capacity,
    p_public_venue_confirmed: input.publicVenueConfirmed,
    p_adult_supervision_confirmed: input.adultSupervisionConfirmed,
  });
  if (error) throw error;
  if (typeof data !== 'string') throw new Error('Сервер не вернул идентификатор заявки на матч.');
  return data;
}

export async function listMyMatchSubmissions(): Promise<MatchSubmission[]> {
  const { data, error } = await supabase.rpc('list_my_match_submissions');
  if (error) throw error;
  return (data ?? []) as MatchSubmission[];
}

export async function listMatchComments(matchId: string): Promise<MatchComment[]> {
  const { data, error } = await supabase.rpc('list_match_comments', {
    p_match_id: matchId,
    p_limit: 50,
  });
  if (error) throw error;
  return (data ?? []) as MatchComment[];
}

export async function addMatchComment(matchId: string, body: string): Promise<string> {
  const { data, error } = await supabase.rpc('add_match_comment', {
    p_match_id: matchId,
    p_body: body.trim(),
  });
  if (error) throw error;
  if (typeof data !== 'string') throw new Error('Сервер не вернул идентификатор комментария.');
  return data;
}

export async function deleteMatchComment(commentId: string): Promise<void> {
  const { error } = await supabase.rpc('delete_match_comment', { p_comment_id: commentId });
  if (error) throw error;
}
