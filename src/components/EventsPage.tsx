import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import {
  AlertCircle, CalendarDays, CheckCircle2, Clock3, Loader2, MapPin,
  Plus, RefreshCw, Search, Users, XCircle,
} from 'lucide-react';
import { useAuth } from '@/lib/authContext';
import MatchMediaImage from '@/components/MatchMediaImage';
import { LAUNCH_CITY, SPORT_CATEGORIES } from '@/lib/types';
import {
  joinEvent, leaveEvent, listEvents, listMyEventSubmissions, listPendingEvents,
  reviewEvent, submitEvent,
  type MyEventSubmission, type PendingEvent, type PublicEvent,
} from '@/lib/events';
import { filterPublicEvents } from '@/lib/eventSearch';

type View = 'browse' | 'create' | 'mine' | 'review';

const statusText: Record<string, string> = {
  pending: 'На проверке',
  approved: 'Одобрена',
  rejected: 'Отклонена',
  cancelled: 'Отменена',
};

function sportLabel(key: string) {
  return SPORT_CATEGORIES.find((sport) => sport.key === key)?.label ?? 'Спорт';
}

const SPORT_LABELS = Object.fromEntries(
  SPORT_CATEGORIES.map((sport) => [sport.key, sport.label]),
);

function formatDate(value: string) {
  return new Intl.DateTimeFormat('ru-RU', {
    timeZone: 'Europe/Moscow',
    weekday: 'short', day: 'numeric', month: 'long',
    hour: '2-digit', minute: '2-digit',
  }).format(new Date(value));
}

function moscowLocalInput(date: Date) {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Moscow',
    year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
  }).formatToParts(date);
  const get = (type: string) => parts.find((part) => part.type === type)?.value ?? '';
  return get('year') + '-' + get('month') + '-' + get('day') + 'T' + get('hour') + ':' + get('minute');
}

function minLocalDateTime() {
  return moscowLocalInput(new Date(Date.now() + 13 * 60 * 60 * 1000));
}

function toIso(value: string) {
  // The form is explicitly labelled MSK; Moscow currently uses UTC+03:00.
  const parsed = new Date(value + ':00+03:00');
  if (!Number.isFinite(parsed.getTime())) throw new Error('Проверь дату и время.');
  return parsed.toISOString();
}

function EventCard({
  event, busy, onToggle,
}: {
  event: PublicEvent;
  busy: boolean;
  onToggle: (event: PublicEvent) => void;
}) {
  const full = event.registered_count >= event.capacity && !event.is_registered;
  return (
    <article className="rounded-3xl border border-white/10 bg-ink-900/70 p-5 shadow-lg shadow-black/10">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="rounded-full bg-spark-500/15 px-3 py-1 text-xs font-semibold text-spark-300">{sportLabel(event.sport_key)}</span>
        <span className="text-xs text-white/45">{event.city}</span>
      </div>
      <h2 className="mt-4 text-xl font-extrabold tracking-tight">{event.title}</h2>
      <p className="mt-2 whitespace-pre-wrap text-sm leading-6 text-white/65">{event.description}</p>
      <div className="mt-4 space-y-2 text-sm text-white/75">
        <p className="flex items-start gap-2"><CalendarDays className="mt-0.5 h-4 w-4 shrink-0 text-spark-400" />{formatDate(event.starts_at)}</p>
        <p className="flex items-start gap-2"><Clock3 className="mt-0.5 h-4 w-4 shrink-0 text-white/45" />До {new Intl.DateTimeFormat('ru-RU', { timeZone: 'Europe/Moscow', hour: '2-digit', minute: '2-digit' }).format(new Date(event.ends_at))}</p>
        <p className="flex items-start gap-2"><MapPin className="mt-0.5 h-4 w-4 shrink-0 text-white/45" /><span>{event.venue_name} · {event.venue_area}</span></p>
        <p className="flex items-start gap-2"><Users className="mt-0.5 h-4 w-4 shrink-0 text-white/45" /><span>{event.organizer_name}</span></p>
      </div>
      <div className="mt-5 flex flex-wrap items-center justify-between gap-3 border-t border-white/10 pt-4">
        <span className="text-xs text-white/55">Записано: {event.registered_count} / {event.capacity}</span>
        <button
          type="button"
          disabled={busy || full}
          onClick={() => onToggle(event)}
          className={'rounded-full px-4 py-2.5 text-sm font-bold transition disabled:cursor-not-allowed disabled:opacity-40 ' + (event.is_registered ? 'border border-white/20 text-white/80 hover:bg-white/10' : 'bg-spark-500 text-white hover:bg-orange-500')}
        >
          {busy ? 'Сохранение…' : event.is_registered ? 'Отменить запись' : full ? 'Мест нет' : 'Записаться'}
        </button>
      </div>
      <p className="mt-3 text-[11px] leading-5 text-white/40">Запись не заменяет согласование участия с тренером или ответственным взрослым. Список других участников закрыт.</p>
    </article>
  );
}

function SubmissionForm({ onSubmitted, onCancel }: { onSubmitted: () => void; onCancel: () => void }) {
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [sportKey, setSportKey] = useState('volleyball');
  const [startsAt, setStartsAt] = useState('');
  const [endsAt, setEndsAt] = useState('');
  const [organizerName, setOrganizerName] = useState('');
  const [venueName, setVenueName] = useState('');
  const [venueArea, setVenueArea] = useState('');
  const [capacity, setCapacity] = useState('16');
  const [publicVenueConfirmed, setPublicVenueConfirmed] = useState(false);
  const [adultSupervisionConfirmed, setAdultSupervisionConfirmed] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    let start: Date;
    let end: Date;
    try {
      start = new Date(toIso(startsAt));
      end = new Date(toIso(endsAt));
    } catch {
      setError('Укажи корректные дату и время по Москве.');
      return;
    }
    if (start.getTime() < Date.now() + 12 * 60 * 60 * 1000) {
      setError('Мероприятие нужно планировать минимум за 12 часов.');
      return;
    }
    if (end <= start || end.getTime() - start.getTime() > 6 * 60 * 60 * 1000) {
      setError('Окончание должно быть позже начала, длительность — не более 6 часов.');
      return;
    }
    if (!publicVenueConfirmed || !adultSupervisionConfirmed) {
      setError('Подтверди публичную площадку и присмотр ответственного взрослого.');
      return;
    }

    setSaving(true);
    try {
      await submitEvent({
        title, description, sportKey, startsAt: toIso(startsAt), endsAt: toIso(endsAt),
        organizerName, venueName, venueArea, capacity: Number(capacity),
        publicVenueConfirmed, adultSupervisionConfirmed,
      });
      onSubmitted();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось отправить заявку.');
    } finally {
      setSaving(false);
    }
  };

  const fieldClass = 'mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none placeholder:text-white/30 focus:border-spark-500/70';
  const labelClass = 'block text-xs font-semibold text-white/65';

  return (
    <form onSubmit={(e) => void handleSubmit(e)} className="rounded-3xl border border-white/10 bg-ink-900/70 p-5 sm:p-7">
      <div className="mb-5">
        <h2 className="text-xl font-extrabold">Предложить мероприятие</h2>
        <p className="mt-1 text-sm leading-6 text-white/50">Заявка останется закрытой до независимой проверки и назначения взрослого оператора.</p>
      </div>
      {error && <div role="alert" className="mb-4 flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200"><AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />{error}</div>}
      <div className="grid gap-4 sm:grid-cols-2">
        <label className={labelClass}>Название
          <input required minLength={5} maxLength={100} value={title} onChange={(e) => setTitle(e.target.value)} className={fieldClass} placeholder="Открытая тренировка по волейболу" />
        </label>
        <label className={labelClass}>Вид спорта
          <select value={sportKey} onChange={(e) => setSportKey(e.target.value)} className={fieldClass}>
            {SPORT_CATEGORIES.map((sport) => <option key={sport.key} value={sport.key}>{sport.label}</option>)}
          </select>
        </label>
        <label className={labelClass}>Начало (МСК)
          <input required type="datetime-local" min={minLocalDateTime()} value={startsAt} onChange={(e) => setStartsAt(e.target.value)} className={fieldClass} />
        </label>
        <label className={labelClass}>Окончание (МСК)
          <input required type="datetime-local" min={startsAt || minLocalDateTime()} value={endsAt} onChange={(e) => setEndsAt(e.target.value)} className={fieldClass} />
        </label>
        <label className={labelClass + ' sm:col-span-2'}>Описание
          <textarea required minLength={10} maxLength={500} rows={3} value={description} onChange={(e) => setDescription(e.target.value)} className={fieldClass} placeholder="Формат, уровень подготовки, что взять с собой. Не добавляй личные контакты." />
        </label>
        <label className={labelClass}>Организатор / секция
          <input required minLength={2} maxLength={120} value={organizerName} onChange={(e) => setOrganizerName(e.target.value)} className={fieldClass} placeholder="Название клуба или спортивной школы" />
        </label>
        <label className={labelClass}>Публичная спортивная площадка
          <input required minLength={2} maxLength={120} value={venueName} onChange={(e) => setVenueName(e.target.value)} className={fieldClass} placeholder="Название спорткомплекса или арены" />
        </label>
        <label className={labelClass}>Район или станция метро
          <input required minLength={2} maxLength={100} value={venueArea} onChange={(e) => setVenueArea(e.target.value)} className={fieldClass} placeholder="Например, район Сокол" />
        </label>
        <label className={labelClass}>Лимит мест
          <select value={capacity} onChange={(e) => setCapacity(e.target.value)} className={fieldClass}>
            {[4, 6, 8, 10, 12, 16, 20, 24, 30].map((n) => <option key={n} value={n}>{n} участников</option>)}
          </select>
        </label>
      </div>
      <div className="mt-5 space-y-3 rounded-2xl border border-white/10 bg-ink-950/70 p-4">
        <label className="flex items-start gap-3 text-sm leading-5 text-white/75">
          <input type="checkbox" checked={publicVenueConfirmed} onChange={(e) => setPublicVenueConfirmed(e.target.checked)} className="mt-0.5 h-4 w-4 accent-orange-500" />
          <span>Подтверждаю, что это общедоступная спортивная площадка, а не частный адрес.</span>
        </label>
        <label className="flex items-start gap-3 text-sm leading-5 text-white/75">
          <input type="checkbox" checked={adultSupervisionConfirmed} onChange={(e) => setAdultSupervisionConfirmed(e.target.checked)} className="mt-0.5 h-4 w-4 accent-orange-500" />
          <span>Подтверждаю, что организатор и ответственный взрослый / тренер согласовали мероприятие и будут присутствовать.</span>
        </label>
      </div>
      <p className="mt-4 text-xs leading-5 text-white/45">Не указывай домашний адрес, номер телефона, личные аккаунты, точные координаты или данные несовершеннолетних. Для проверки модератор может запросить подтверждение организатора и площадки вне публичной карточки.</p>
      <div className="mt-5 flex flex-wrap gap-2">
        <button type="submit" disabled={saving || !publicVenueConfirmed || !adultSupervisionConfirmed} className="inline-flex items-center gap-2 rounded-full bg-spark-500 px-5 py-3 text-sm font-bold text-white disabled:opacity-40">
          {saving ? <Loader2 className="h-4 w-4 animate-spin" /> : <Plus className="h-4 w-4" />} Отправить на проверку
        </button>
        <button type="button" onClick={onCancel} disabled={saving} className="rounded-full border border-white/15 px-5 py-3 text-sm font-semibold text-white/75">Назад</button>
      </div>
    </form>
  );
}

function MySubmissions({ rows }: { rows: MyEventSubmission[] }) {
  if (!rows.length) return <p className="rounded-2xl border border-dashed border-white/15 p-8 text-center text-sm text-white/45">Пока нет отправленных заявок.</p>;
  return (
    <div className="space-y-3">
      {rows.map((row) => (
        <article key={row.id} className="rounded-2xl border border-white/10 bg-ink-900/70 p-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h3 className="font-bold">{row.title}</h3>
            <span className="rounded-full bg-white/10 px-3 py-1 text-xs text-white/70">{statusText[row.status] ?? row.status}</span>
          </div>
          <p className="mt-2 text-xs text-white/50">{formatDate(row.starts_at)}</p>
          {row.moderator_note && <p className="mt-3 text-sm text-white/65">Комментарий модератора: {row.moderator_note}</p>}
        </article>
      ))}
    </div>
  );
}

function EventReviewQueue({ rows, onReviewed }: { rows: PendingEvent[]; onReviewed: () => void }) {
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [checks, setChecks] = useState<Record<string, { venue: boolean; adult: boolean }>>({});
  const [saving, setSaving] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  if (!rows.length) return <p className="rounded-2xl border border-dashed border-white/15 p-8 text-center text-sm text-white/45">Новых заявок на мероприятия нет.</p>;

  const act = async (row: PendingEvent, decision: 'approved' | 'rejected') => {
    const verified = checks[row.id] ?? { venue: false, adult: false };
    const note = notes[row.id] ?? '';
    if (decision === 'approved' && (!verified.venue || !verified.adult)) {
      setError('Для одобрения нужно подтвердить площадку и ответственного взрослого.');
      return;
    }
    if (decision === 'rejected' && note.trim().length < 4) {
      setError('Укажи причину отклонения.');
      return;
    }
    setSaving(row.id);
    setError(null);
    try {
      await reviewEvent(row.id, decision, note, verified.venue, verified.adult);
      onReviewed();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось сохранить решение.');
    } finally {
      setSaving(null);
    }
  };

  return (
    <div className="space-y-4">
      {error && <p role="alert" className="rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200">{error}</p>}
      {rows.map((row) => {
        const verified = checks[row.id] ?? { venue: false, adult: false };
        return (
          <article key={row.id} className="rounded-2xl border border-white/10 bg-ink-900/70 p-5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="rounded-full bg-amber-400/10 px-3 py-1 text-xs text-amber-200">Ожидает проверки</span>
              <span className="text-xs text-white/40">Заявитель: {row.created_by_nickname ?? 'Профиль недоступен'}</span>
            </div>
            <h3 className="mt-3 text-lg font-bold">{row.title}</h3>
            <p className="mt-2 whitespace-pre-wrap text-sm text-white/65">{row.description}</p>
            {row.image_path && <MatchMediaImage path={row.image_path} alt={row.title} className="mt-4 aspect-[16/9] max-w-lg rounded-xl bg-white/[0.03]" />}
            <div className="mt-3 grid gap-2 text-sm text-white/65 sm:grid-cols-2">
              <p>{sportLabel(row.sport_key)}</p>
              <p>{formatDate(row.starts_at)}</p>
              <p>Площадка: {row.venue_name} · {row.venue_area}</p>
              <p>Организатор: {row.organizer_name}</p>
              <p>Лимит мест: {row.capacity}</p>
            </div>
            <div className="mt-4 space-y-3 rounded-xl border border-white/10 bg-ink-950 p-3">
              <label className="flex items-start gap-2 text-xs leading-5 text-white/70">
                <input type="checkbox" checked={verified.venue} onChange={(e) => setChecks((p) => ({ ...p, [row.id]: { ...(p[row.id] ?? { venue: false, adult: false }), venue: e.target.checked } }))} className="mt-0.5 accent-orange-500" />
                Публичная спортивная площадка проверена независимо от текста заявки.
              </label>
              <label className="flex items-start gap-2 text-xs leading-5 text-white/70">
                <input type="checkbox" checked={verified.adult} onChange={(e) => setChecks((p) => ({ ...p, [row.id]: { ...(p[row.id] ?? { venue: false, adult: false }), adult: e.target.checked } }))} className="mt-0.5 accent-orange-500" />
                Ответственный взрослый / тренер и его участие проверены.
              </label>
            </div>
            <label className="mt-3 block text-xs text-white/60">Комментарий модератора
              <textarea rows={2} maxLength={500} value={notes[row.id] ?? ''} onChange={(e) => setNotes((p) => ({ ...p, [row.id]: e.target.value }))} className="mt-1 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2 text-sm text-white outline-none focus:border-spark-500/70" placeholder="Для отказа укажи причину; для одобрения — дополнительные условия." />
            </label>
            <div className="mt-4 flex flex-wrap gap-2">
              <button type="button" disabled={saving === row.id || !verified.venue || !verified.adult} onClick={() => void act(row, 'approved')} className="inline-flex items-center gap-2 rounded-full bg-emerald-600 px-4 py-2 text-xs font-bold text-white disabled:opacity-40">
                {saving === row.id ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <CheckCircle2 className="h-3.5 w-3.5" />} Одобрить
              </button>
              <button type="button" disabled={saving === row.id} onClick={() => void act(row, 'rejected')} className="inline-flex items-center gap-2 rounded-full border border-rose-400/30 px-4 py-2 text-xs font-bold text-rose-200 disabled:opacity-40">
                <XCircle className="h-3.5 w-3.5" /> Отклонить
              </button>
            </div>
          </article>
        );
      })}
    </div>
  );
}

export default function EventsPage() {
  const { user } = useAuth();
  const isModerator = user?.app_metadata?.role === 'moderator';
  const [view, setView] = useState<View>('browse');
  const [filter, setFilter] = useState('');
  const [search, setSearch] = useState('');
  const [events, setEvents] = useState<PublicEvent[]>([]);
  const [mine, setMine] = useState<MyEventSubmission[]>([]);
  const [pending, setPending] = useState<PendingEvent[]>([]);
  const [busyEvent, setBusyEvent] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const refreshRequestId = useRef(0);

  const refresh = useCallback(async () => {
    const requestId = ++refreshRequestId.current;
    setLoading(true);
    setError(null);
    try {
      if (view === 'review') {
        if (!isModerator) throw new Error('Доступ только для модераторов.');
        const rows = await listPendingEvents();
        if (requestId === refreshRequestId.current) setPending(rows);
      } else if (view === 'mine') {
        const rows = await listMyEventSubmissions();
        if (requestId === refreshRequestId.current) setMine(rows);
      } else if (view === 'browse') {
        const rows = await listEvents(filter);
        if (requestId === refreshRequestId.current) setEvents(rows);
      }
    } catch (cause) {
      if (requestId === refreshRequestId.current) {
        setError(cause instanceof Error ? cause.message : 'Не удалось загрузить данные.');
      }
    } finally {
      if (requestId === refreshRequestId.current) setLoading(false);
    }
  }, [view, filter, isModerator]);

  useEffect(() => {
    void refresh();
    return () => { refreshRequestId.current += 1; };
  }, [refresh]);

  const visibleEvents = useMemo(
    () => filterPublicEvents(events, search, SPORT_LABELS),
    [events, search],
  );
  const eventCount = visibleEvents.length;

  const toggleRegistration = async (event: PublicEvent) => {
    const requestId = ++refreshRequestId.current;
    setBusyEvent(event.id);
    setError(null);
    setNotice(null);
    try {
      if (event.is_registered) await leaveEvent(event.id);
      else await joinEvent(event.id);
      const updated = await listEvents(filter);
      if (requestId === refreshRequestId.current) setEvents(updated);
    } catch (cause) {
      if (requestId === refreshRequestId.current) {
        setError(cause instanceof Error ? cause.message : 'Не удалось обновить запись.');
      }
    } finally {
      if (requestId === refreshRequestId.current) setBusyEvent(null);
    }
  };

  const submitComplete = () => {
    setNotice('Заявка отправлена. Она появится в расписании только после проверки.');
    setView('mine');
  };

  const navClass = (selected: boolean) => 'rounded-full border px-4 py-2 text-xs font-semibold transition ' + (selected ? 'border-spark-400 bg-spark-500/15 text-white' : 'border-white/10 text-white/55 hover:bg-white/5');

  return (
    <section className="iskra-page mx-auto max-w-6xl px-4 py-7 sm:px-6 sm:py-9">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <CalendarDays className="h-6 w-6 text-spark-400" />
            <h1 className="font-display text-2xl font-extrabold tracking-tight sm:text-3xl">Спортивные события</h1>
          </div>
          <p className="mt-2 max-w-2xl text-sm leading-6 text-white/55">Москва · заявки на открытые тренировки и соревнования. Публикация и запись закрыты, пока доверенный взрослый оператор не назначен и не подтверждён администратором.</p>
        </div>
        <button type="button" onClick={() => void refresh()} disabled={loading} className="inline-flex items-center gap-2 rounded-full border border-white/15 px-4 py-2 text-sm text-white/70 disabled:opacity-40">
          <RefreshCw className="h-4 w-4" /> Обновить
        </button>
      </header>

      <div className="mt-6 flex flex-wrap gap-2">
        <button type="button" onClick={() => { setView('browse'); setNotice(null); }} className={navClass(view === 'browse')}>Афиша</button>
        <button type="button" onClick={() => { setView('create'); setError(null); }} className={navClass(view === 'create')}>Предложить событие</button>
        <button type="button" onClick={() => { setView('mine'); setNotice(null); }} className={navClass(view === 'mine')}>Мои заявки</button>
        {isModerator && <button type="button" onClick={() => { setView('review'); setNotice(null); }} className={navClass(view === 'review')}>Проверка заявок</button>}
      </div>

      {notice && <p role="status" className="mt-5 flex items-start gap-2 rounded-xl border border-emerald-500/25 bg-emerald-500/10 p-3 text-sm text-emerald-200"><CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0" />{notice}</p>}
      {error && <p role="alert" className="mt-5 flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200"><AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />{error}</p>}

      {view === 'browse' && (
        <>
          <div className="mt-5 flex flex-wrap items-end gap-3">
            <label className="text-xs font-semibold text-white/55">Вид спорта
              <select value={filter} onChange={(e) => setFilter(e.target.value)} className="mt-1.5 block rounded-full border border-white/10 bg-ink-900 px-3 py-2.5 text-xs text-white">
                <option value="">Все виды спорта</option>
                {SPORT_CATEGORIES.map((sport) => <option key={sport.key} value={sport.key}>{sport.label}</option>)}
              </select>
            </label>
            <label className="min-w-[220px] flex-1 text-xs font-semibold text-white/55">
              Поиск по событию, площадке или району
              <span className="relative mt-1.5 block">
                <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-white/35" aria-hidden="true" />
                <input
                  type="search"
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                  aria-label="Поиск по названию, площадке, району и виду спорта"
                  placeholder="Например, волейбол или Сокол"
                  className="w-full rounded-full border border-white/10 bg-ink-900 py-2.5 pl-9 pr-4 text-xs text-white placeholder:text-white/30 outline-none focus:border-spark-500/60"
                />
              </span>
            </label>
            <span className="pb-2 text-xs text-white/40">{eventCount} событий</span>
          </div>
          {loading && <div className="flex justify-center py-16"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>}
          {!loading && events.length === 0 && <div className="mt-6 rounded-3xl border border-dashed border-white/15 p-10 text-center"><CalendarDays className="mx-auto h-8 w-8 text-white/30" /><p className="mt-3 font-semibold text-white/70">Пока нет опубликованных событий</p><p className="mt-1 text-sm text-white/40">Предложи мероприятие спортивной секции — после проверки оно появится здесь.</p></div>}
          {!loading && events.length > 0 && visibleEvents.length === 0 && <div className="mt-6 rounded-3xl border border-dashed border-white/15 p-10 text-center"><Search className="mx-auto h-8 w-8 text-white/30" /><p className="mt-3 font-semibold text-white/70">Ничего не найдено</p><p className="mt-1 text-sm text-white/40">Измени запрос или выбери другой вид спорта.</p><button type="button" onClick={() => { setSearch(''); setFilter(''); }} className="mt-4 rounded-full border border-white/15 px-4 py-2 text-xs font-semibold text-white/70 hover:bg-white/5">Сбросить фильтры</button></div>}
          {!loading && visibleEvents.length > 0 && <div className="mt-5 grid gap-4 lg:grid-cols-2">{visibleEvents.map((event) => <EventCard key={event.id} event={event} busy={busyEvent === event.id} onToggle={(row) => void toggleRegistration(row)} />)}</div>}
        </>
      )}

      {view === 'create' && <div className="mt-5"><SubmissionForm onSubmitted={() => void submitComplete()} onCancel={() => setView('browse')} /></div>}

      {view === 'mine' && (
        <div className="mt-5">
          {loading ? <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div> : <MySubmissions rows={mine} />}
        </div>
      )}

      {view === 'review' && (
        <div className="mt-5">
          <p className="mb-4 rounded-2xl border border-amber-300/20 bg-amber-300/5 p-4 text-sm leading-6 text-amber-100/80">Проверять и одобрять может только назначенный взрослый оператор с ролью модератора. Пока администратор базы не назначит его и не включит публикацию, сервер отклоняет все попытки одобрения.</p>
          {loading ? <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div> : <EventReviewQueue rows={pending} onReviewed={() => void refresh()} />}
        </div>
      )}

      <p className="mt-8 border-t border-white/10 pt-4 text-xs leading-5 text-white/35">Площадка: {LAUNCH_CITY}. Публикация отключена до назначения взрослого оператора. Точные адреса, телефоны и список участников публично не раскрываются.</p>
    </section>
  );
}