export function getEventConfirmationError({ publicVenueConfirmed, adultSupervisionConfirmed }) {
  if (!publicVenueConfirmed || !adultSupervisionConfirmed) {
    return 'Для отправки заявки нужны подтверждения публичной площадки и присутствия ответственного взрослого.';
  }
  return null;
}
