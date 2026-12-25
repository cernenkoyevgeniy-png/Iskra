import { supabase } from '@/lib/supabase';
import { LAUNCH_CITY } from '@/lib/types';
import { getEventConfirmationError } from '@/lib/eventRules.js';
import { normalizeSportsBackendError } from '@/lib/sportsBackendError.js';

export type EventStatus = 'pending' | 'approved' | 'rejected' | 'cancelled';

export type PublicEvent = {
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
};

export type MyEventSubmission = {
  id: string;
  title: string;
  status: EventStatus;
  starts_at: string;
  ends_at: string;
  moderator_note: string | null;
  created_at: string;
};

export type PendingEvent = {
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
  created_at: string;
  created_by_nickname: string | null;
  image_path: string | null;
};

export type EventSubmissionInput = {
  title: string;
  description: string;
  sportKey: string;
  startsAt: string;
  endsAt: string;
  organizerName: string;
  venueName: string;
  venueArea: string;
  capacity: number;
  publicVenueConfirmed: boolean;
  adultSupervisionConfirmed: boolean;
};

export async function listEvents(sportKey?: string): Promise<PublicEvent[]> {
  const { data, error } = await supabase.rpc('list_events', {
    p_city: LAUNCH_CITY,
    p_sport_key: sportKey || null,
    p_limit: 50,
  });
  if (error) throw normalizeSportsBackendError(error);
  return (data ?? []) as PublicEvent[];
}

export async function submitEvent(input: EventSubmissionInput): Promise<string> {
  const confirmationError = getEventConfirmationError(input);
  if (confirmationError) throw new Error(confirmationError);
  const { data, error } = await supabase.rpc('create_event_submission', {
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
  if (error) throw normalizeSportsBackendError(error);
  if (typeof data !== 'string') throw new Error('Сервер не вернул идентификатор заявки.');
  return data;
}

export async function listMyEventSubmissions(): Promise<MyEventSubmission[]> {
  const { data, error } = await supabase.rpc('list_my_event_submissions');
  if (error) throw normalizeSportsBackendError(error);
  return (data ?? []) as MyEventSubmission[];
}

export async function joinEvent(eventId: string): Promise<void> {
  const { error } = await supabase.rpc('join_event', { p_event_id: eventId });
  if (error) throw normalizeSportsBackendError(error);
}

export async function leaveEvent(eventId: string): Promise<void> {
  const { error } = await supabase.rpc('leave_event', { p_event_id: eventId });
  if (error) throw normalizeSportsBackendError(error);
}

export async function listPendingEvents(): Promise<PendingEvent[]> {
  const { data, error } = await supabase.rpc('list_pending_events');
  if (error) throw normalizeSportsBackendError(error);
  return (data ?? []) as PendingEvent[];
}

export async function reviewEvent(
  eventId: string,
  decision: 'approved' | 'rejected',
  note: string,
  publicVenueVerified: boolean,
  adultSupervisionVerified: boolean,
): Promise<void> {
  const { error } = await supabase.rpc('review_event', {
    p_event_id: eventId,
    p_decision: decision,
    p_note: note.trim() || null,
    p_public_venue_verified: publicVenueVerified,
    p_adult_supervision_verified: adultSupervisionVerified,
  });
  if (error) throw normalizeSportsBackendError(error);
}