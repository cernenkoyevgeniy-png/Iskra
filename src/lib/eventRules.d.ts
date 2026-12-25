export type EventConfirmations = {
  publicVenueConfirmed: boolean;
  adultSupervisionConfirmed: boolean;
};

export function getEventConfirmationError(input: EventConfirmations): string | null;
