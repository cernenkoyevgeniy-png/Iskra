export const MIN_PASSWORD_LENGTH = 8;

/**
 * Shared client-side password validation for signup and password recovery.
 * Supabase remains authoritative; this helper only keeps UI rules consistent.
 */
export function getPasswordValidationError(password, confirmation) {
  if (typeof password !== 'string') {
    return 'Пароль должен быть текстом';
  }
  if (password.length < MIN_PASSWORD_LENGTH) {
    return `Пароль должен быть не короче ${MIN_PASSWORD_LENGTH} символов`;
  }
  if (confirmation !== undefined) {
    if (typeof confirmation !== 'string') {
      return 'Подтверждение пароля должно быть текстом';
    }
    if (password !== confirmation) {
      return 'Пароли не совпадают';
    }
  }
  return null;
}
