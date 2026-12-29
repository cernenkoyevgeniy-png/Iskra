export const SPORTS_BACKEND_NOT_READY_MESSAGE =
  'Спортивный модуль ещё не подключён к базе данных. Ничего не сохранено и участники не записаны. Попробуй позже.';

function readErrorField(error, field) {
  if (!error || typeof error !== 'object') return '';
  const value = error[field];
  return typeof value === 'string' ? value : '';
}

function readErrorStatus(error) {
  if (!error || typeof error !== 'object') return '';
  const value = error.statusCode ?? error.status;
  return typeof value === 'number' && Number.isFinite(value)
    ? String(value)
    : typeof value === 'string' ? value : '';
}

export function normalizeSportsBackendError(error) {
  const code = readErrorField(error, 'code');
  const message = readErrorField(error, 'message');
  const status = readErrorStatus(error);
  const missingBackend = (
    code === 'PGRST202' ||
    code === 'PGRST205' ||
    code === '42883' ||
    code === '42P01' ||
    status === '404' ||
    /could not find (?:the )?(?:function|table)|schema cache|relation .* does not exist|bucket .* not found/i.test(message)
  );

  if (missingBackend) return new Error(SPORTS_BACKEND_NOT_READY_MESSAGE);
  if (error instanceof Error) return error;
  return new Error(message || 'Не удалось выполнить операцию. Попробуй ещё раз.');
}
