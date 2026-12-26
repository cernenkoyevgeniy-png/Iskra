import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import {
  AlertCircle, CalendarDays, CheckCircle2, Clock3, Loader2, MapPin,
  Flag, ImagePlus, MessageCircle, Plus, RefreshCw, Search, Send, ShieldCheck, ThumbsDown, ThumbsUp, Trash2, Users, X,
} from 'lucide-react';
import { useAuth } from '@/lib/authContext';
import { SPORT_CATEGORIES } from '@/lib/types';
import { filterPublicMatches } from '@/lib/matchSearch';
import { normalizeImageFile } from '@/lib/avatar';
import MatchMediaImage from '@/components/MatchMediaImage';
import type { EventSubmissionInput, EventStatus } from '@/lib/events';
import { joinEvent, leaveEvent } from '@/lib/events';
import {
  addMatchComment, cancelMyMatchSubmission, cancelMyPublishedMatch, deleteMatchComment, listMatchComments,
  listMatchInterestVotes, listMyMatchNotifications, markMyMatchNotificationRead, submitMatchReport,
  listMatches, listMyRegisteredMatches, reportMatchComment, setMatchInterestVote, listMyMatchSubmissions, listMyOrphanedMatchMedia,
  submitMatch, uploadMatchCoverImage, uploadMatchCommentImage, deleteMatchMediaObject, MatchMediaCleanupError,
  type MatchComment, type MatchCommentReportReason, type MatchInterestSummary, type MatchInterestVote,
  type MatchNotification, type MatchReportReason, type MatchSubmission, type PublicMatch,
} from '@/lib/matches';

type View = 'browse' | 'create' | 'mine' | 'registered';

const statusText: Record<EventStatus, string> = {
  pending: 'На проверке',
  approved: 'Одобрена',
  rejected: 'Отклонена',
  cancelled: 'Отменена',
};

function sportLabel(key: string) {
  return SPORT_CATEGORIES.find((sport) => sport.key === key)?.label ?? 'Спорт';
}

function formatDate(value: string) {
  return new Intl.DateTimeFormat('ru-RU', {
    timeZone: 'Europe/Moscow',
    weekday: 'short',
    day: 'numeric',
    month: 'long',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(value));
}

function moscowLocalInput(date: Date) {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Moscow',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(date);
  const get = (type: string) => parts.find((part) => part.type === type)?.value ?? '';
  return get('year') + '-' + get('month') + '-' + get('day') + 'T' + get('hour') + ':' + get('minute');
}

function minLocalDateTime() {
  return moscowLocalInput(new Date(Date.now() + 13 * 60 * 60 * 1000));
}

function toIso(value: string) {
  const parsed = new Date(value + ':00+03:00');
  if (!Number.isFinite(parsed.getTime())) throw new Error('Проверь дату и время по Москве.');
  return parsed.toISOString();
}

function MatchCard({
  match,
  busy,
  interest,
  interestBusy,
  onToggle,
  onInterestChange,
  onCommentCountChange,
  onOrphanedPhotoAdded,
}: {
  match: PublicMatch;
  busy: boolean;
  interest: MatchInterestSummary;
  interestBusy: boolean;
  onToggle: (match: PublicMatch) => void;
  onInterestChange: (matchId: string, vote: MatchInterestVote) => void;
  onCommentCountChange: (matchId: string, delta: number) => void;
  onOrphanedPhotoAdded: (path: string) => Promise<void>;
}) {
  const { user } = useAuth();
  const full = match.registered_count >= match.capacity && !match.is_registered;
  const [commentsOpen, setCommentsOpen] = useState(false);
  const [comments, setComments] = useState<MatchComment[]>([]);
  const [commentsLoading, setCommentsLoading] = useState(false);
  const [hasOlderComments, setHasOlderComments] = useState(false);
  const [loadingOlderComments, setLoadingOlderComments] = useState(false);
  const [commentsError, setCommentsError] = useState<string | null>(null);
  const [draft, setDraft] = useState('');
  const [commentImageBlob, setCommentImageBlob] = useState<Blob | null>(null);
  const [commentImagePreview, setCommentImagePreview] = useState<string | null>(null);
  const [commentImageError, setCommentImageError] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const sendInFlight = useRef(false);
  const [deleting, setDeleting] = useState<string | null>(null);
  const [reportingCommentId, setReportingCommentId] = useState<string | null>(null);
  const [reportReason, setReportReason] = useState<MatchCommentReportReason>('inappropriate');
  const [reportDetails, setReportDetails] = useState('');
  const [reportSaving, setReportSaving] = useState<string | null>(null);
  const [reportedCommentIds, setReportedCommentIds] = useState<string[]>([]);
  const [reportNotice, setReportNotice] = useState<string | null>(null);
  const [matchReportOpen, setMatchReportOpen] = useState(false);
  const [matchReportReason, setMatchReportReason] = useState<MatchReportReason>('unsafe_location');
  const [matchReportDetails, setMatchReportDetails] = useState('');
  const [matchReportSaving, setMatchReportSaving] = useState(false);
  const [matchReported, setMatchReported] = useState(false);
  const [matchReportError, setMatchReportError] = useState<string | null>(null);

  const refreshComments = useCallback(async () => {
    setCommentsLoading(true);
    setCommentsError(null);
    try {
      const rows = await listMatchComments(match.id);
      setComments(rows);
      setHasOlderComments(rows.length === 50);
    } catch (cause) {
      setCommentsError(cause instanceof Error ? cause.message : 'Не удалось загрузить комментарии.');
    } finally {
      setCommentsLoading(false);
    }
  }, [match.id]);

  const loadOlderComments = async () => {
    const oldest = comments[0];
    if (!oldest || loadingOlderComments) return;
    setLoadingOlderComments(true);
    setCommentsError(null);
    try {
      const olderRows = await listMatchComments(match.id, oldest);
      setHasOlderComments(olderRows.length === 50);
      setComments((current) => {
        const byId = new Map<string, MatchComment>();
        for (const comment of [...olderRows, ...current]) byId.set(comment.id, comment);
        return [...byId.values()].sort((a, b) =>
          a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id)
        );
      });
    } catch (cause) {
      setCommentsError(cause instanceof Error ? cause.message : 'Не удалось загрузить предыдущие комментарии.');
    } finally {
      setLoadingOlderComments(false);
    }
  };

  useEffect(() => {
    if (commentsOpen) void refreshComments();
  }, [commentsOpen, refreshComments]);

  useEffect(() => {
    return () => { if (commentImagePreview) URL.revokeObjectURL(commentImagePreview); };
  }, [commentImagePreview]);

  const sendComment = async (e: FormEvent) => {
    e.preventDefault();
    const body = draft.trim();
    if (!body || sendInFlight.current) return;
    sendInFlight.current = true;
    setSending(true);
    setCommentsError(null);
    let uploadedPath: string | null = null;
    try {
      if (commentImageBlob) {
        if (!user?.id) throw new Error('Войди в аккаунт, чтобы прикрепить фото.');
        uploadedPath = await uploadMatchCommentImage(user.id, match.id, commentImageBlob);
      }
      try {
        await addMatchComment(match.id, body, uploadedPath);
        onCommentCountChange(match.id, 1);
      } catch (cause) {
        const pathToClean = uploadedPath;
        if (pathToClean) {
          try {
            await deleteMatchMediaObject(pathToClean);
          } catch {
            await onOrphanedPhotoAdded(pathToClean);
          }
        }
        throw cause;
      }
      setDraft('');
      setCommentImageBlob(null);
      setCommentImagePreview(null);
      setCommentImageError(null);
      await refreshComments();
    } catch (cause) {
      setCommentsError(cause instanceof Error ? cause.message : 'Не удалось отправить комментарий.');
    } finally {
      sendInFlight.current = false;
      setSending(false);
    }
  };

  const removeComment = async (commentId: string) => {
    if (deleting) return;
    setDeleting(commentId);
    setCommentsError(null);
    try {
      const photoPath = comments.find((comment) => comment.id === commentId)?.image_path ?? null;
      let photoCleanupFailed = false;
      await deleteMatchComment(commentId);
      onCommentCountChange(match.id, -1);
      if (photoPath) {
        try {
          await deleteMatchMediaObject(photoPath);
        } catch {
          photoCleanupFailed = true;
          await onOrphanedPhotoAdded(photoPath);
        }
      }
      await refreshComments();
      if (photoCleanupFailed) {
        setCommentsError('Комментарий удалён. Фото осталось закрытым в хранилище; очистку можно повторить ниже.');
      }
    } catch (cause) {
      setCommentsError(cause instanceof Error ? cause.message : 'Не удалось удалить комментарий.');
    } finally {
      setDeleting(null);
    }
  };

  const submitMatchListingReport = async (event: FormEvent) => {
    event.preventDefault();
    if (matchReportSaving || matchReported) return;
    setMatchReportSaving(true);
    setMatchReportError(null);
    setReportNotice(null);
    try {
      await submitMatchReport(match.id, matchReportReason, matchReportDetails);
      setMatchReported(true);
      setMatchReportOpen(false);
      setMatchReportDetails('');
      setReportNotice('Жалоба на матч отправлена назначенному модератору.');
    } catch (cause) {
      setMatchReportError(cause instanceof Error ? cause.message : 'Не удалось отправить жалобу на матч.');
    } finally {
      setMatchReportSaving(false);
    }
  };

  const submitCommentReport = async (event: FormEvent, commentId: string) => {
    event.preventDefault();
    if (reportSaving) return;
    setReportSaving(commentId);
    setReportNotice(null);
    setCommentsError(null);
    try {
      await reportMatchComment(commentId, reportReason, reportDetails);
      setReportedCommentIds((current) => [...current, commentId]);
      setReportingCommentId(null);
      setReportDetails('');
      setReportNotice('Жалоба отправлена. Её рассмотрит назначенный модератор.');
    } catch (cause) {
      setCommentsError(cause instanceof Error ? cause.message : 'Не удалось отправить жалобу.');
    } finally {
      setReportSaving(null);
    }
  };

  return (
    <article className="overflow-hidden rounded-3xl border border-white/10 bg-ink-900/70 shadow-xl shadow-black/10">
      {match.image_path && <MatchMediaImage path={match.image_path} alt={match.title} className="aspect-[16/9] w-full bg-white/[0.03]" />}
      <div className="border-b border-white/10 bg-gradient-to-r from-spark-500/10 via-transparent to-transparent px-5 py-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <span className="rounded-full bg-spark-500/15 px-3 py-1 text-xs font-semibold text-spark-300">{sportLabel(match.sport_key)}</span>
          <span className="inline-flex items-center gap-1.5 text-xs text-white/50"><MapPin className="h-3.5 w-3.5 text-spark-400" />{match.city}</span>
        </div>
        <h2 className="mt-3 text-xl font-extrabold tracking-tight text-white">{match.title}</h2>
        <p className="mt-2 whitespace-pre-wrap text-sm leading-6 text-white/65">{match.description}</p>
      </div>

      <div className="grid gap-3 px-5 py-4 sm:grid-cols-2">
        <p className="flex items-start gap-2 text-sm text-white/75"><CalendarDays className="mt-0.5 h-4 w-4 shrink-0 text-spark-400" />{formatDate(match.starts_at)}</p>
        <p className="flex items-start gap-2 text-sm text-white/75"><Clock3 className="mt-0.5 h-4 w-4 shrink-0 text-white/45" />До {new Intl.DateTimeFormat('ru-RU', { timeZone: 'Europe/Moscow', hour: '2-digit', minute: '2-digit' }).format(new Date(match.ends_at))}</p>
        <p className="flex items-start gap-2 text-sm text-white/75"><MapPin className="mt-0.5 h-4 w-4 shrink-0 text-white/45" /><span>{match.venue_name} · {match.venue_area}</span></p>
        <p className="flex items-start gap-2 text-sm text-white/75"><Users className="mt-0.5 h-4 w-4 shrink-0 text-white/45" /><span>{match.organizer_name}</span></p>
      </div>

      <div className="flex flex-wrap items-center justify-between gap-3 border-t border-white/10 px-5 py-4">
        <span className="text-xs text-white/50">Участники: {match.registered_count} / {match.capacity}</span>
        <button
          type="button"
          disabled={busy || full}
          onClick={() => onToggle(match)}
          className={'rounded-full px-4 py-2.5 text-sm font-bold transition disabled:cursor-not-allowed disabled:opacity-40 ' + (match.is_registered ? 'border border-white/20 text-white/80 hover:bg-white/10' : 'bg-spark-500 text-white hover:bg-orange-500')}
        >
          {busy ? 'Сохранение…' : match.is_registered ? 'Отменить запись' : full ? 'Мест нет' : 'Записаться'}
        </button>
      </div>

      <div className="border-t border-white/10 px-5 py-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <span className="text-xs text-white/40">Проблема с объявлением?</span>
          {matchReported ? (
            <span className="text-xs text-emerald-200/75">Жалоба отправлена</span>
          ) : (
            <button type="button" onClick={() => setMatchReportOpen((open) => !open)} className="inline-flex items-center gap-1.5 rounded-full border border-white/10 px-3 py-1.5 text-xs text-white/55 transition hover:border-amber-300/30 hover:text-amber-100">
              <Flag className="h-3.5 w-3.5" /> Пожаловаться на матч
            </button>
          )}
        </div>
        {matchReportError && <p role="alert" className="mt-2 text-xs text-rose-200">{matchReportError}</p>}
        {matchReportOpen && !matchReported && (
          <form onSubmit={(event) => void submitMatchListingReport(event)} className="mt-3 space-y-2 rounded-xl border border-white/10 bg-ink-950/60 p-3">
            <label className="block text-xs font-semibold text-white/65">Причина жалобы
              <select value={matchReportReason} onChange={(event) => setMatchReportReason(event.target.value as MatchReportReason)} className="mt-1.5 w-full rounded-lg border border-white/10 bg-ink-900 px-3 py-2 text-xs text-white">
                <option value="unsafe_location">Небезопасная площадка или обстоятельства</option>
                <option value="misleading">Недостоверная информация</option>
                <option value="personal_data">Личные данные или контакты</option>
                <option value="spam">Спам</option>
                <option value="inappropriate">Неподходящий контент</option>
                <option value="other">Другая причина</option>
              </select>
            </label>
            <textarea value={matchReportDetails} onChange={(event) => setMatchReportDetails(event.target.value)} maxLength={500} rows={2} placeholder="Пояснение (необязательно)" className="w-full resize-y rounded-lg border border-white/10 bg-ink-900 px-3 py-2 text-xs text-white outline-none focus:border-spark-500/60" />
            <div className="flex flex-wrap gap-2">
              <button type="submit" disabled={matchReportSaving} className="rounded-full bg-spark-500 px-3 py-2 text-xs font-bold text-white disabled:opacity-40">{matchReportSaving ? 'Отправка…' : 'Отправить жалобу'}</button>
              <button type="button" disabled={matchReportSaving} onClick={() => setMatchReportOpen(false)} className="rounded-full border border-white/15 px-3 py-2 text-xs text-white/65 disabled:opacity-40">Отмена</button>
            </div>
          </form>
        )}
      </div>

      <div className="border-t border-white/10 px-5 py-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <span className="text-xs font-semibold text-white/65">Оценка матча</span>
          <span className="text-[10px] text-white/35">Голоса анонимны · выбор можно изменить</span>
        </div>
        <div className="mt-2 flex flex-wrap gap-2">
          <button
            type="button"
            disabled={interestBusy}
            aria-label={interest.my_vote === 1 ? 'Убрать голос за матч' : 'Голосовать за матч'}
            aria-pressed={interest.my_vote === 1}
            onClick={() => onInterestChange(match.id, interest.my_vote === 1 ? null : 1)}
            className={'inline-flex items-center gap-2 rounded-full border px-3.5 py-2 text-xs font-bold transition disabled:opacity-40 ' + (interest.my_vote === 1 ? 'border-emerald-400/50 bg-emerald-500/15 text-emerald-200' : 'border-white/15 text-white/70 hover:bg-white/5')}
          >
            <ThumbsUp className="h-3.5 w-3.5" />
            За · {interest.positive_count}
          </button>
          <button
            type="button"
            disabled={interestBusy}
            aria-label={interest.my_vote === -1 ? 'Убрать голос против матча' : 'Голосовать против матча'}
            aria-pressed={interest.my_vote === -1}
            onClick={() => onInterestChange(match.id, interest.my_vote === -1 ? null : -1)}
            className={'inline-flex items-center gap-2 rounded-full border px-3.5 py-2 text-xs font-bold transition disabled:opacity-40 ' + (interest.my_vote === -1 ? 'border-rose-400/50 bg-rose-500/15 text-rose-200' : 'border-white/15 text-white/70 hover:bg-white/5')}
          >
            <ThumbsDown className="h-3.5 w-3.5" />
            Против · {interest.negative_count}
          </button>
        </div>
      </div>

      <div className="border-t border-white/10">
        <button
          type="button"
          aria-expanded={commentsOpen}
          onClick={() => setCommentsOpen((open) => !open)}
          className="flex w-full items-center justify-between px-5 py-3.5 text-sm font-semibold text-white/75 transition hover:bg-white/[0.035] hover:text-white"
        >
          <span className="inline-flex items-center gap-2"><MessageCircle className="h-4 w-4 text-spark-400" />Комментарии</span>
          <span className="rounded-full bg-white/10 px-2.5 py-1 text-xs text-white/65">{match.comment_count}</span>
        </button>

        {commentsOpen && (
          <div className="space-y-3 border-t border-white/10 px-5 py-4">
            {commentsError && <p role="alert" className="rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-xs text-rose-200">{commentsError}</p>}
            {reportNotice && <p role="status" className="rounded-xl border border-emerald-500/25 bg-emerald-500/10 p-3 text-xs text-emerald-200">{reportNotice}</p>}
            {commentsLoading && <div className="flex justify-center py-4"><Loader2 className="h-5 w-5 animate-spin text-white/45" /></div>}
            {!commentsLoading && hasOlderComments && (
              <button
                type="button"
                onClick={() => void loadOlderComments()}
                disabled={loadingOlderComments}
                className="w-full rounded-xl border border-white/10 px-3 py-2 text-xs font-semibold text-white/65 transition hover:bg-white/5 disabled:opacity-40"
              >
                {loadingOlderComments ? 'Загрузка…' : 'Загрузить предыдущие комментарии'}
              </button>
            )}
            {!commentsLoading && comments.length === 0 && <p className="py-2 text-center text-xs text-white/40">Пока нет комментариев. Начни обсуждение.</p>}
            {!commentsLoading && comments.map((comment) => (
              <div key={comment.id} className="rounded-2xl bg-white/[0.035] px-3.5 py-3">
                <div className="flex items-center justify-between gap-3">
                  <p className="truncate text-xs font-bold text-spark-300">{comment.author_nickname}</p>
                  <div className="flex shrink-0 items-center gap-2">
                    <time className="text-[10px] text-white/35">{new Date(comment.created_at).toLocaleString('ru-RU', { timeZone: 'Europe/Moscow', day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' })}</time>
                    {!comment.is_mine && (reportedCommentIds.includes(comment.id) ? (
                      <span className="text-[10px] text-emerald-200/75">Жалоба отправлена</span>
                    ) : (
                      <button type="button" onClick={() => { setReportingCommentId((current) => current === comment.id ? null : comment.id); setReportNotice(null); }} aria-label="Пожаловаться на комментарий" className="rounded-full p-1 text-white/35 transition hover:bg-amber-500/10 hover:text-amber-200">
                        <Flag className="h-3.5 w-3.5" />
                      </button>
                    ))}
                    {comment.is_mine && (
                      <button type="button" onClick={() => void removeComment(comment.id)} disabled={deleting === comment.id} aria-label="Удалить комментарий" className="rounded-full p-1 text-white/35 transition hover:bg-rose-500/10 hover:text-rose-300 disabled:opacity-40">
                        {deleting === comment.id ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Trash2 className="h-3.5 w-3.5" />}
                      </button>
                    )}
                  </div>
                </div>
                <p className="mt-1 whitespace-pre-wrap break-words text-sm leading-5 text-white/75">{comment.body}</p>
                {comment.image_path && <MatchMediaImage path={comment.image_path} alt="Фото в комментарии" className="mt-3 aspect-[4/3] max-w-sm rounded-xl bg-white/[0.03]" />}
                {comment.is_mine && comment.image_status === 'pending' && <p className="mt-2 text-[10px] text-amber-200/75">Фото ожидает проверки модератором</p>}
                {comment.is_mine && comment.image_status === 'rejected' && <p className="mt-2 text-[10px] text-rose-200/75">Фото не прошло проверку</p>}
                {reportingCommentId === comment.id && (
                  <form onSubmit={(event) => void submitCommentReport(event, comment.id)} className="mt-3 space-y-2 rounded-xl border border-white/10 bg-ink-950/70 p-3">
                    <p className="text-xs font-semibold text-white/75">Причина жалобы</p>
                    <select value={reportReason} onChange={(event) => setReportReason(event.target.value as MatchCommentReportReason)} className="w-full rounded-lg border border-white/10 bg-ink-900 px-3 py-2 text-xs text-white">
                      <option value="inappropriate">Неподходящий контент</option>
                      <option value="harassment">Оскорбления или травля</option>
                      <option value="personal_data">Личные данные или контакты</option>
                      <option value="spam">Спам</option>
                      <option value="other">Другая причина</option>
                    </select>
                    <textarea value={reportDetails} onChange={(event) => setReportDetails(event.target.value)} maxLength={500} rows={2} placeholder="Пояснение (необязательно)" className="w-full resize-y rounded-lg border border-white/10 bg-ink-900 px-3 py-2 text-xs text-white outline-none focus:border-spark-500/60" />
                    <div className="flex flex-wrap gap-2">
                      <button type="submit" disabled={reportSaving === comment.id} className="rounded-full bg-spark-500 px-3 py-2 text-xs font-bold text-white disabled:opacity-40">{reportSaving === comment.id ? 'Отправка…' : 'Отправить жалобу'}</button>
                      <button type="button" disabled={reportSaving === comment.id} onClick={() => setReportingCommentId(null)} className="rounded-full border border-white/15 px-3 py-2 text-xs text-white/65 disabled:opacity-40">Отмена</button>
                    </div>
                  </form>
                )}
              </div>
            ))}
            {commentImageError && <p role="alert" className="text-xs text-rose-200">{commentImageError}</p>}
            {commentImagePreview && (
              <div className="relative w-36 overflow-hidden rounded-xl border border-white/10">
                <img src={commentImagePreview} alt="Предпросмотр фото комментария" className="aspect-square w-full object-cover" />
                <button type="button" disabled={sending} onClick={() => { setCommentImageBlob(null); setCommentImagePreview(null); }} aria-label="Убрать фото" className="absolute right-2 top-2 rounded-full bg-black/70 p-1.5 text-white"><X className="h-3.5 w-3.5" /></button>
              </div>
            )}
            <form onSubmit={(e) => void sendComment(e)} className="flex items-end gap-2">
              <textarea
                value={draft}
                disabled={sending}
                onChange={(e) => setDraft(e.target.value)}
                maxLength={500}
                rows={2}
                placeholder="Написать комментарий…"
                className="min-h-11 flex-1 resize-y rounded-xl border border-white/10 bg-ink-950 px-3 py-2.5 text-sm text-white outline-none placeholder:text-white/30 focus:border-spark-500/60"
              />
              <label className={`inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-full border border-white/15 text-white/70 transition ${sending ? "cursor-not-allowed opacity-40" : "cursor-pointer hover:bg-white/5"}`} aria-disabled={sending} title="Прикрепить фото">
                <ImagePlus className="h-4 w-4" />
                <input type="file" accept="image/jpeg,image/png,image/webp" className="sr-only" disabled={sending} onChange={async (event) => {
                  const file = event.target.files?.[0];
                  event.target.value = '';
                  if (!file) return;
                  setCommentImageError(null);
                  try {
                    const { blob } = await normalizeImageFile(file);
                    if (blob.size > 2 * 1024 * 1024) throw new Error('Фото слишком большое после обработки. Выбери другое.');
                    setCommentImageBlob(blob);
                    setCommentImagePreview(URL.createObjectURL(blob));
                  } catch (cause) {
                    setCommentImageError(cause instanceof Error ? cause.message : 'Не удалось обработать фото.');
                  }
                }} />
              </label>
              <button type="submit" disabled={sending || !draft.trim()} aria-label="Отправить комментарий" className="inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-spark-500 text-white transition hover:bg-orange-500 disabled:opacity-40">
                {sending ? <Loader2 className="h-4 w-4 animate-spin" /> : <Send className="h-4 w-4" />}
              </button>
            </form>
            <p className="text-[10px] leading-4 text-white/35">Фото — до 2 МБ, JPEG после обработки. Фото комментариев сначала проверяются модератором; не добавляй личные данные и контакты.</p>
          </div>
        )}
      </div>
    </article>
  );
}

function MatchSubmissionForm({
  onSubmitted,
  onCancel,
  onOrphanedPhotoAdded,
  onOrphanedPhotoResolved,
}: {
  onSubmitted: (imageAttached: boolean) => void;
  onCancel: () => void;
  onOrphanedPhotoAdded: (path: string) => Promise<void>;
  onOrphanedPhotoResolved: (path: string) => void;
}) {
  const { profile, user } = useAuth();
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [sportKey, setSportKey] = useState('volleyball');
  const [startsAt, setStartsAt] = useState('');
  const [endsAt, setEndsAt] = useState('');
  const [organizerName, setOrganizerName] = useState(profile?.nickname?.trim() || '');
  const [venueName, setVenueName] = useState('');
  const [venueArea, setVenueArea] = useState('');
  const [capacity, setCapacity] = useState('12');
  const [coverImageBlob, setCoverImageBlob] = useState<Blob | null>(null);
  const [coverImagePreview, setCoverImagePreview] = useState<string | null>(null);
  const [coverImageError, setCoverImageError] = useState<string | null>(null);
  const [coverCleanupPath, setCoverCleanupPath] = useState<string | null>(null);
  const [coverCleanupBusy, setCoverCleanupBusy] = useState(false);
  const [pendingSubmissionCompletion, setPendingSubmissionCompletion] = useState(false);
  const [publicVenueConfirmed, setPublicVenueConfirmed] = useState(false);
  const [adultSupervisionConfirmed, setAdultSupervisionConfirmed] = useState(false);
  const [saving, setSaving] = useState(false);
  const submissionInFlight = useRef(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    return () => { if (coverImagePreview) URL.revokeObjectURL(coverImagePreview); };
  }, [coverImagePreview]);

  const retryCoverImageCleanup = async () => {
    if (!coverCleanupPath || coverCleanupBusy) return;
    setCoverCleanupBusy(true);
    try {
      await deleteMatchMediaObject(coverCleanupPath);
      onOrphanedPhotoResolved(coverCleanupPath);
      setCoverCleanupPath(null);
      setError(null);
      if (pendingSubmissionCompletion) onSubmitted(false);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось очистить временное фото.');
    } finally {
      setCoverCleanupBusy(false);
    }
  };

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    if (saving || pendingSubmissionCompletion || submissionInFlight.current) return;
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
      setError('Матч нужно планировать минимум за 12 часов.');
      return;
    }
    if (start.getTime() > Date.now() + 90 * 24 * 60 * 60 * 1000) {
      setError('Матч можно запланировать не более чем на 90 дней вперёд.');
      return;
    }
    if (end <= start || end.getTime() - start.getTime() > 6 * 60 * 60 * 1000) {
      setError('Окончание должно быть позже начала, длительность — не более 6 часов.');
      return;
    }
    if (!publicVenueConfirmed || !adultSupervisionConfirmed) {
      setError('Подтверди публичную площадку и присутствие ответственного взрослого / тренера.');
      return;
    }

    const input: EventSubmissionInput = {
      title, description, sportKey, startsAt: toIso(startsAt), endsAt: toIso(endsAt),
      organizerName, venueName, venueArea, capacity: Number(capacity),
      publicVenueConfirmed, adultSupervisionConfirmed,
    };

    submissionInFlight.current = true;
    setSaving(true);
    try {
      const matchId = await submitMatch(input);
      let imageAttached = !coverImageBlob;
      let cleanupMustBeRetried = false;
      if (coverImageBlob) {
        if (!user?.id) {
          imageAttached = false;
        } else {
          try {
            await uploadMatchCoverImage(user.id, matchId, coverImageBlob);
            imageAttached = true;
          } catch (cause) {
            if (cause instanceof MatchMediaCleanupError) {
              setCoverCleanupPath(cause.path);
              await onOrphanedPhotoAdded(cause.path);
              setPendingSubmissionCompletion(true);
              cleanupMustBeRetried = true;
              setError(cause.message);
            } else {
              setError(cause instanceof Error ? 'Матч создан, но фото не загрузилось: ' + cause.message : 'Матч создан, но фото не удалось загрузить.');
            }
          }
        }
      }
      if (!cleanupMustBeRetried) onSubmitted(imageAttached);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось отправить матч на проверку.');
    } finally {
      submissionInFlight.current = false;
      setSaving(false);
    }
  };

  const fieldsDisabled = saving || pendingSubmissionCompletion;
  const fieldClass = 'mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none placeholder:text-white/30 focus:border-spark-500/70';
  const labelClass = 'block text-xs font-semibold text-white/65';

  return (
    <form onSubmit={(e) => void handleSubmit(e)} className="rounded-3xl border border-white/10 bg-ink-900/70 p-5 sm:p-7">
      <div className="mb-5">
        <div className="flex items-center justify-between gap-3">
          <h2 className="text-xl font-extrabold text-white">Создать матч</h2>
          <span className="rounded-full border border-spark-500/25 bg-spark-500/10 px-3 py-1 text-xs font-bold text-spark-200">Москва</span>
        </div>
        <p className="mt-2 text-sm leading-6 text-white/50">Заполни данные матча. Заявка станет доступна другим участникам только после независимой проверки площадки и ответственного взрослого.</p>
      </div>

      {error && <div role="alert" className="mb-4 flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200"><AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />{error}</div>}
      {pendingSubmissionCompletion && <p className="mb-3 text-xs leading-5 text-amber-100/80">Матч уже создан. Перед выходом из формы заверши очистку временного фото.</p>}
      {coverCleanupPath && (
        <button
          type="button"
          onClick={() => void retryCoverImageCleanup()}
          disabled={coverCleanupBusy}
          className="mb-4 rounded-full border border-amber-300/30 px-4 py-2 text-xs font-semibold text-amber-100 disabled:opacity-40"
        >
          {coverCleanupBusy ? 'Очистка…' : 'Повторить очистку временного фото'}
        </button>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        <label className={labelClass}>Название матча
          <input disabled={fieldsDisabled} required minLength={5} maxLength={100} value={title} onChange={(e) => setTitle(e.target.value)} className={fieldClass} placeholder="Волейбол 4×4 · любительский матч" />
        </label>
        <label className={labelClass}>Вид спорта
          <select disabled={fieldsDisabled} value={sportKey} onChange={(e) => setSportKey(e.target.value)} className={fieldClass}>
            {SPORT_CATEGORIES.map((sport) => <option key={sport.key} value={sport.key}>{sport.label}</option>)}
          </select>
        </label>
        <label className={labelClass}>Начало (МСК)
          <input disabled={fieldsDisabled} required type="datetime-local" min={minLocalDateTime()} value={startsAt} onChange={(e) => setStartsAt(e.target.value)} className={fieldClass} />
        </label>
        <label className={labelClass}>Окончание (МСК)
          <input disabled={fieldsDisabled} required type="datetime-local" min={startsAt || minLocalDateTime()} value={endsAt} onChange={(e) => setEndsAt(e.target.value)} className={fieldClass} />
        </label>
        <label className={labelClass + ' sm:col-span-2'}>Описание
          <textarea disabled={fieldsDisabled} required minLength={10} maxLength={500} rows={3} value={description} onChange={(e) => setDescription(e.target.value)} className={fieldClass} placeholder="Формат, уровень игры, что взять с собой. Не добавляй личные контакты." />
        </label>
        <label className={labelClass}>Организатор / секция
          <input disabled={fieldsDisabled} required minLength={2} maxLength={120} value={organizerName} onChange={(e) => setOrganizerName(e.target.value)} className={fieldClass} placeholder="Имя организатора или название секции" />
        </label>
        <label className={labelClass}>Публичная спортивная площадка
          <input disabled={fieldsDisabled} required minLength={2} maxLength={120} value={venueName} onChange={(e) => setVenueName(e.target.value)} className={fieldClass} placeholder="Название спорткомплекса или арены" />
        </label>
        <label className={labelClass}>Район или станция метро
          <input disabled={fieldsDisabled} required minLength={2} maxLength={100} value={venueArea} onChange={(e) => setVenueArea(e.target.value)} className={fieldClass} placeholder="Например, район Сокол" />
        </label>
        <label className={labelClass}>Лимит участников
          <select disabled={fieldsDisabled} value={capacity} onChange={(e) => setCapacity(e.target.value)} className={fieldClass}>
            {[2, 4, 6, 8, 10, 12, 16, 20, 24, 30].map((n) => <option key={n} value={n}>{n} участников</option>)}
          </select>
        </label>
      </div>

      <div className="mt-5 rounded-2xl border border-white/10 bg-ink-950/50 p-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <p className="text-sm font-bold text-white">Фото матча</p>
            <p className="mt-1 text-xs text-white/45">Добавь изображение площадки или спортивного зала. До 2 МБ.</p>
          </div>
          <label className={`inline-flex items-center gap-2 rounded-full border border-white/15 px-4 py-2 text-xs font-semibold text-white/75 ${fieldsDisabled ? "cursor-not-allowed opacity-40" : "cursor-pointer hover:bg-white/5"}`} aria-disabled={fieldsDisabled}>
            <ImagePlus className="h-4 w-4" /> Выбрать фото
            <input type="file" accept="image/jpeg,image/png,image/webp" className="sr-only" disabled={fieldsDisabled} onChange={async (event) => {
              const file = event.target.files?.[0];
              event.target.value = '';
              if (!file) return;
              setCoverImageError(null);
              try {
                const { blob } = await normalizeImageFile(file);
                if (blob.size > 2 * 1024 * 1024) throw new Error('Фото слишком большое после обработки. Выбери другое.');
                setCoverImageBlob(blob);
                setCoverImagePreview(URL.createObjectURL(blob));
              } catch (cause) {
                setCoverImageError(cause instanceof Error ? cause.message : 'Не удалось обработать фото.');
              }
            }} />
          </label>
        </div>
        {coverImageError && <p role="alert" className="mt-3 text-xs text-rose-200">{coverImageError}</p>}
        {coverImagePreview && (
          <div className="relative mt-3 max-w-sm overflow-hidden rounded-xl border border-white/10">
            <img src={coverImagePreview} alt="Предпросмотр фото матча" className="aspect-[16/9] w-full object-cover" />
            <button type="button" disabled={fieldsDisabled} onClick={() => { setCoverImageBlob(null); setCoverImagePreview(null); }} aria-label="Убрать фото матча" className="absolute right-2 top-2 rounded-full bg-black/70 p-2 text-white"><X className="h-4 w-4" /></button>
          </div>
        )}
      </div>

      <div className="mt-5 space-y-3 rounded-2xl border border-white/10 bg-ink-950/70 p-4">
        <label className="flex items-start gap-3 text-sm leading-5 text-white/75">
          <input type="checkbox" disabled={fieldsDisabled} checked={publicVenueConfirmed} onChange={(e) => setPublicVenueConfirmed(e.target.checked)} className="mt-0.5 h-4 w-4 accent-orange-500" />
          <span>Подтверждаю, что это общедоступная спортивная площадка, а не частный адрес.</span>
        </label>
        <label className="flex items-start gap-3 text-sm leading-5 text-white/75">
          <input type="checkbox" disabled={fieldsDisabled} checked={adultSupervisionConfirmed} onChange={(e) => setAdultSupervisionConfirmed(e.target.checked)} className="mt-0.5 h-4 w-4 accent-orange-500" />
          <span>Подтверждаю, что ответственный взрослый / тренер согласовал матч и будет присутствовать.</span>
        </label>
      </div>

      <p className="mt-4 text-xs leading-5 text-white/45">Не публикуй домашние адреса, точные координаты, номера телефонов, личные аккаунты или данные других несовершеннолетних. Заявки остаются закрытыми до независимой проверки.</p>

      <div className="mt-5 flex flex-wrap gap-2">
        <button type="submit" disabled={saving || pendingSubmissionCompletion || !publicVenueConfirmed || !adultSupervisionConfirmed} className="inline-flex items-center gap-2 rounded-full bg-spark-500 px-5 py-3 text-sm font-bold text-white disabled:opacity-40">
          {saving ? <Loader2 className="h-4 w-4 animate-spin" /> : <Plus className="h-4 w-4" />} Отправить на проверку
        </button>
        <button type="button" onClick={onCancel} disabled={fieldsDisabled} className="rounded-full border border-white/15 px-5 py-3 text-sm font-semibold text-white/75">Назад</button>
      </div>
    </form>
  );
}

function MyMatches({
  rows,
  notifications,
  busyId,
  notificationBusyId,
  onCancel,
  onCancelPublished,
  onMarkNotificationRead,
}: {
  rows: MatchSubmission[];
  notifications: MatchNotification[];
  busyId: string | null;
  notificationBusyId: string | null;
  onCancel: (matchId: string) => void;
  onCancelPublished: (matchId: string) => void;
  onMarkNotificationRead: (notificationId: string) => void;
}) {
  return (
    <div className="space-y-4">
      {notifications.length > 0 && (
        <section className="rounded-2xl border border-sky-300/20 bg-sky-300/[0.035] p-4">
          <div className="flex items-center justify-between gap-2">
            <h3 className="text-sm font-bold text-sky-100">Уведомления по матчам</h3>
            <span className="text-xs text-white/40">{notifications.filter((item) => !item.read_at).length} новых</span>
          </div>
          <div className="mt-3 space-y-2">
            {notifications.map((item) => (
              <article key={item.notification_id} className="rounded-xl border border-white/10 bg-ink-950/60 p-3">
                <div className="flex flex-wrap items-start justify-between gap-2">
                  <div className="min-w-0 flex-1">
                    <p className="text-xs font-bold text-white">{item.match_title}</p>
                    <p className="mt-1 whitespace-pre-wrap text-xs leading-5 text-white/65">{item.message}</p>
                    <time className="mt-2 block text-[10px] text-white/35">
                      {new Date(item.created_at).toLocaleString('ru-RU', { timeZone: 'Europe/Moscow' })}
                    </time>
                  </div>
                  {!item.read_at && (
                    <button
                      type="button"
                      disabled={notificationBusyId === item.notification_id}
                      onClick={() => onMarkNotificationRead(item.notification_id)}
                      className="rounded-full border border-sky-300/25 px-3 py-1.5 text-[10px] font-semibold text-sky-100 disabled:opacity-40"
                    >
                      {notificationBusyId === item.notification_id ? 'Сохранение…' : 'Прочитано'}
                    </button>
                  )}
                </div>
              </article>
            ))}
          </div>
        </section>
      )}

      {!rows.length ? (
        <p className="rounded-2xl border border-dashed border-white/15 p-8 text-center text-sm text-white/45">Ты ещё не отправлял матчи на проверку.</p>
      ) : (
        rows.map((row) => (
          <article key={row.id} className="rounded-2xl border border-white/10 bg-ink-900/70 p-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h3 className="font-bold text-white">{row.title}</h3>
              <span className="rounded-full bg-white/10 px-3 py-1 text-xs text-white/70">{statusText[row.status] ?? row.status}</span>
            </div>
            <p className="mt-2 text-xs text-white/50">{formatDate(row.starts_at)}</p>
            {row.image_path && <MatchMediaImage path={row.image_path} alt={row.title} className="mt-3 aspect-[16/9] max-w-md rounded-xl bg-white/[0.03]" />}
            {row.moderator_note && <p className="mt-3 text-sm text-white/65">Комментарий модератора: {row.moderator_note}</p>}
            {row.status === 'pending' && (
              <div className="mt-4 flex flex-wrap items-center justify-between gap-3 border-t border-white/10 pt-3">
                <p className="text-xs text-white/40">Пока заявка не рассмотрена, её можно отозвать.</p>
                <button
                  type="button"
                  disabled={Boolean(busyId)}
                  onClick={() => onCancel(row.id)}
                  className="rounded-full border border-rose-400/30 px-3.5 py-2 text-xs font-semibold text-rose-200 transition hover:bg-rose-500/10 disabled:opacity-40"
                >
                  {busyId === row.id ? 'Отзываем…' : 'Отозвать заявку'}
                </button>
              </div>
            )}
            {row.status === 'approved' && new Date(row.starts_at).getTime() > Date.now() && (
              <div className="mt-4 flex flex-wrap items-center justify-between gap-3 border-t border-white/10 pt-3">
                <p className="text-xs text-white/40">Участники получат уведомление об отмене.</p>
                <button
                  type="button"
                  disabled={Boolean(busyId)}
                  onClick={() => onCancelPublished(row.id)}
                  className="rounded-full border border-rose-400/30 px-3.5 py-2 text-xs font-semibold text-rose-200 transition hover:bg-rose-500/10 disabled:opacity-40"
                >
                  {busyId === row.id ? 'Отменяем…' : 'Отменить опубликованный матч'}
                </button>
              </div>
            )}
          </article>
        ))
      )}
    </div>
  );
}
export default function MatchesPage() {
  const { user } = useAuth();
  const [view, setView] = useState<View>('browse');
  const [filter, setFilter] = useState('');
  const [search, setSearch] = useState('');
  const [matches, setMatches] = useState<PublicMatch[]>([]);
  const [mine, setMine] = useState<MatchSubmission[]>([]);
  const [matchNotifications, setMatchNotifications] = useState<MatchNotification[]>([]);
  const [notificationBusyId, setNotificationBusyId] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [busyMatch, setBusyMatch] = useState<string | null>(null);
  const [interestByMatchId, setInterestByMatchId] = useState<Record<string, MatchInterestSummary>>({});
  const [busyInterestMatchId, setBusyInterestMatchId] = useState<string | null>(null);
  const [busySubmissionId, setBusySubmissionId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [orphanedPhotoPaths, setOrphanedPhotoPaths] = useState<string[]>([]);
  const [cleaningOrphanedPhotos, setCleaningOrphanedPhotos] = useState(false);
  const [orphanedPhotoError, setOrphanedPhotoError] = useState<string | null>(null);
  const refreshRequestId = useRef(0);
  const orphanedPhotoRequestId = useRef(0);

  const sportLabels = useMemo(
    () => Object.fromEntries(SPORT_CATEGORIES.map((sport) => [sport.key, sport.label])),
    [],
  );
  const visibleMatches = useMemo(
    () => filterPublicMatches(matches, search, sportLabels),
    [matches, search, sportLabels],
  );

  const refresh = useCallback(async () => {
    const requestId = ++refreshRequestId.current;
    setLoading(true);
    setError(null);
    try {
      if (view === 'browse' || view === 'registered') {
        const rows = view === 'registered'
          ? await listMyRegisteredMatches(filter)
          : await listMatches(filter);
        const summaries = await listMatchInterestVotes(rows.map((match) => match.id));
        if (requestId === refreshRequestId.current) {
          const nextInterest: Record<string, MatchInterestSummary> = {};
          for (const match of rows) {
            nextInterest[match.id] = {
              match_id: match.id,
              positive_count: 0,
              negative_count: 0,
              my_vote: null,
            };
          }
          for (const summary of summaries) nextInterest[summary.match_id] = summary;
          setMatches(rows);
          setInterestByMatchId(nextInterest);
        }
      } else if (view === 'mine') {
        const [rows, notifications] = await Promise.all([
          listMyMatchSubmissions(),
          listMyMatchNotifications(),
        ]);
        if (requestId === refreshRequestId.current) {
          setMine(rows);
          setMatchNotifications(notifications);
        }
      }
    } catch (cause) {
      if (requestId === refreshRequestId.current) {
        setError(cause instanceof Error ? cause.message : 'Не удалось загрузить матчи.');
      }
    } finally {
      if (requestId === refreshRequestId.current) setLoading(false);
    }
  }, [view, filter]);

  useEffect(() => {
    if (view !== 'create') void refresh();
    return () => { refreshRequestId.current += 1; };
  }, [refresh, view]);

  const refreshOrphanedPhotoPaths = useCallback(async () => {
    const requestId = ++orphanedPhotoRequestId.current;
    try {
      const paths = await listMyOrphanedMatchMedia();
      if (requestId !== orphanedPhotoRequestId.current) return;
      const ownedPaths = user?.id
        ? paths.filter((path) => path.startsWith(user.id + '/'))
        : [];
      setOrphanedPhotoPaths((current) => Array.from(new Set([...current, ...ownedPaths])));
      setOrphanedPhotoError(null);
    } catch (cause) {
      if (requestId === orphanedPhotoRequestId.current) {
        setOrphanedPhotoError(cause instanceof Error ? cause.message : 'Не удалось загрузить список временных фото.');
      }
    }
  }, [user?.id]);

  useEffect(() => {
    orphanedPhotoRequestId.current += 1;
    setOrphanedPhotoPaths([]);
    setOrphanedPhotoError(null);
    if (user?.id) void refreshOrphanedPhotoPaths();
    return () => { orphanedPhotoRequestId.current += 1; };
  }, [refreshOrphanedPhotoPaths, user?.id]);

  const addOrphanedPhotoPath = async (path: string) => {
    if (!user?.id || !path.startsWith(user.id + '/')) return;
    const requestId = orphanedPhotoRequestId.current;
    try {
      const eligiblePaths = await listMyOrphanedMatchMedia();
      if (requestId !== orphanedPhotoRequestId.current) return;
      if (eligiblePaths.includes(path)) {
        setOrphanedPhotoPaths((current) => current.includes(path) ? current : [...current, path]);
        setOrphanedPhotoError(null);
      } else {
        setOrphanedPhotoError('Фото связано с жалобой или модерацией. Оно остаётся закрытым и будет очищено назначенным взрослым оператором.');
      }
    } catch (cause) {
      if (requestId !== orphanedPhotoRequestId.current) return;
      // Preserve a local retry affordance when the recovery listing itself is
      // temporarily unavailable; the Storage policy remains the final authority.
      setOrphanedPhotoPaths((current) => current.includes(path) ? current : [...current, path]);
      setOrphanedPhotoError(cause instanceof Error ? cause.message : 'Не удалось проверить статус временного фото.');
    }
  };

  const removeOrphanedPhotoPath = (path: string) => {
    setOrphanedPhotoPaths((current) => current.filter((item) => item !== path));
  };

  const retryOrphanedPhotoCleanup = async () => {
    if (cleaningOrphanedPhotos || orphanedPhotoPaths.length === 0) return;
    setCleaningOrphanedPhotos(true);
    setOrphanedPhotoError(null);
    const attempted = new Set(orphanedPhotoPaths);
    const failed: string[] = [];
    for (const path of attempted) {
      try {
        await deleteMatchMediaObject(path);
      } catch {
        failed.push(path);
      }
    }
    setOrphanedPhotoPaths((current) => Array.from(new Set([
      ...current.filter((path) => !attempted.has(path)),
      ...failed,
    ])));
    setCleaningOrphanedPhotos(false);
    if (failed.length > 0) setOrphanedPhotoError('Часть фото всё ещё не удалось очистить. Проверь, не удерживаются ли они открытой жалобой или модерацией.');
    else setOrphanedPhotoError(null);
  };

  const toggleRegistration = async (match: PublicMatch) => {
    if (busyMatch) return;
    setBusyMatch(match.id);
    setError(null);
    setNotice(null);
    try {
      if (match.is_registered) await leaveEvent(match.id);
      else await joinEvent(match.id);
      await refresh();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось изменить запись на матч.');
    } finally {
      setBusyMatch(null);
    }
  };

  const changeMatchInterest = async (matchId: string, vote: MatchInterestVote) => {
    if (busyInterestMatchId) return;
    setBusyInterestMatchId(matchId);
    setError(null);
    try {
      const summary = await setMatchInterestVote(matchId, vote);
      setInterestByMatchId((current) => ({ ...current, [matchId]: summary }));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось сохранить голос.');
    } finally {
      setBusyInterestMatchId(null);
    }
  };

  const withdrawPendingMatch = async (matchId: string) => {
    if (busySubmissionId) return;
    if (!window.confirm('Отозвать заявку на матч? После этого её нельзя будет отправить обратно.')) return;
    setBusySubmissionId(matchId);
    setError(null);
    setNotice(null);
    try {
      await cancelMyMatchSubmission(matchId);
      setNotice('Заявка на матч отозвана.');
      await refresh();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось отозвать заявку.');
    } finally {
      setBusySubmissionId(null);
    }
  };

  const cancelPublishedMatch = async (matchId: string) => {
    if (busySubmissionId) return;
    const reason = window.prompt('Кратко укажи причину отмены. Этот текст получат записанные участники.');
    if (reason === null) return;
    if (reason.trim().length < 5 || reason.trim().length > 300) {
      setError('Причина отмены должна содержать от 5 до 300 символов.');
      return;
    }
    if (!window.confirm('Отменить опубликованный матч? Все записи будут отменены, участники получат уведомление.')) return;
    setBusySubmissionId(matchId);
    setError(null);
    setNotice(null);
    try {
      const notified = await cancelMyPublishedMatch(matchId, reason);
      setNotice(`Матч отменён. Уведомления отправлены участникам: ${notified}.`);
      await refresh();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось отменить опубликованный матч.');
    } finally {
      setBusySubmissionId(null);
    }
  };

  const markNotificationRead = async (notificationId: string) => {
    if (notificationBusyId) return;
    setNotificationBusyId(notificationId);
    setError(null);
    try {
      await markMyMatchNotificationRead(notificationId);
      setMatchNotifications((current) => current.map((item) => item.notification_id === notificationId
        ? { ...item, read_at: new Date().toISOString() }
        : item));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось отметить уведомление прочитанным.');
    } finally {
      setNotificationBusyId(null);
    }
  };

  const updateCommentCount = useCallback((matchId: string, delta: number) => {
    setMatches((current) => current.map((match) => match.id === matchId
      ? { ...match, comment_count: Math.max(0, match.comment_count + delta) }
      : match));
  }, []);

  const submitted = (imageAttached: boolean) => {
    setNotice(imageAttached ? 'Заявка на матч и фото отправлены. Матч появится после проверки.' : 'Заявка на матч отправлена, но фото не прикрепилось. Заявка сохранена без изображения.');
    setView('mine');
  };

  const tabClass = (selected: boolean) => 'rounded-full border px-4 py-2 text-xs font-semibold transition ' + (selected ? 'border-spark-400 bg-spark-500/15 text-white' : 'border-white/10 text-white/55 hover:bg-white/5');

  return (
    <section className="iskra-page mx-auto max-w-6xl px-4 py-7 sm:px-6 sm:py-9">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <CalendarDays className="h-6 w-6 text-spark-400" />
            <h1 className="font-display text-2xl font-extrabold tracking-tight sm:text-3xl">Матчи в Москве</h1>
          </div>
          <p className="mt-2 max-w-2xl text-sm leading-6 text-white/55">Создавай спортивные матчи, находи состав и обсуждай детали в комментариях. Город запуска — Москва.</p>
        </div>
        <button type="button" onClick={() => void refresh()} disabled={loading || view === 'create'} className="inline-flex items-center gap-2 rounded-full border border-white/15 px-4 py-2 text-sm text-white/70 disabled:opacity-40">
          <RefreshCw className="h-4 w-4" /> Обновить
        </button>
      </header>

      <div className="mt-5 flex flex-wrap gap-2">
        <button type="button" onClick={() => { setView('browse'); setNotice(null); }} className={tabClass(view === 'browse')}>Матчи</button>
        <button type="button" onClick={() => { setView('registered'); setNotice(null); setError(null); }} className={tabClass(view === 'registered')}>Мои записи</button>
        <button type="button" onClick={() => { setView('create'); setError(null); }} className={tabClass(view === 'create')}>Создать матч</button>
        <button type="button" onClick={() => { setView('mine'); setNotice(null); }} className={tabClass(view === 'mine')}>Мои заявки</button>
      </div>

      {notice && <p role="status" className="mt-5 flex items-start gap-2 rounded-xl border border-emerald-500/25 bg-emerald-500/10 p-3 text-sm text-emerald-200"><CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0" />{notice}</p>}
      {error && <p role="alert" className="mt-5 flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200"><AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />{error}</p>}
      {orphanedPhotoError && <p role="alert" className="mt-3 text-xs text-rose-200">{orphanedPhotoError}</p>}
      {view !== 'create' && orphanedPhotoPaths.length > 0 && (
        <div role="status" className="mt-4 flex flex-wrap items-center justify-between gap-3 rounded-xl border border-amber-300/25 bg-amber-300/[0.04] p-3">
          <p className="text-xs text-amber-100/80">Есть {orphanedPhotoPaths.length} временных фото, которые не удалось удалить.</p>
          <button type="button" onClick={() => void retryOrphanedPhotoCleanup()} disabled={cleaningOrphanedPhotos} className="rounded-full border border-amber-300/30 px-3 py-2 text-xs font-semibold text-amber-100 disabled:opacity-40">
            {cleaningOrphanedPhotos ? 'Очистка…' : 'Очистить временные фото'}
          </button>
        </div>
      )}

      <div className="mt-5 flex items-start gap-3 rounded-2xl border border-white/10 bg-white/[0.025] p-4">
        <ShieldCheck className="mt-0.5 h-5 w-5 shrink-0 text-spark-400" />
        <p className="text-xs leading-5 text-white/55">Заявки на матчи проходят независимую проверку. Публикация, запись и комментарии включаются только после назначения и проверки взрослого оператора администратором базы.</p>
      </div>

      {(view === 'browse' || view === 'registered') && (
        <>
          <div className="mt-5 flex flex-wrap items-end gap-3">
            <label className="text-xs font-semibold text-white/55">Вид спорта
              <select value={filter} onChange={(e) => setFilter(e.target.value)} className="mt-1.5 block rounded-full border border-white/10 bg-ink-900 px-3 py-2.5 text-xs text-white">
                <option value="">Все виды спорта</option>
                {SPORT_CATEGORIES.map((sport) => <option key={sport.key} value={sport.key}>{sport.label}</option>)}
              </select>
            </label>
            <label className="min-w-[220px] flex-1 text-xs font-semibold text-white/55">
              Поиск по матчу, секции, площадке или району
              <span className="relative mt-1.5 block">
                <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-white/35" aria-hidden="true" />
                <input
                  type="search"
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                  aria-label="Поиск матчей по названию, секции, площадке и району"
                  placeholder="Например, волейбол или Сокол"
                  className="w-full rounded-full border border-white/10 bg-ink-900 py-2.5 pl-9 pr-4 text-xs text-white placeholder:text-white/30 outline-none focus:border-spark-500/60"
                />
              </span>
            </label>
            <span className="pb-2 text-xs text-white/40">{visibleMatches.length} матчей</span>
          </div>
          {loading && <div className="flex justify-center py-16"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>}
          {!loading && matches.length === 0 && !error && (
            <div className="mt-6 rounded-3xl border border-dashed border-white/15 p-10 text-center">
              <CalendarDays className="mx-auto h-8 w-8 text-white/30" />
              <p className="mt-3 font-semibold text-white/70">{view === 'registered' ? 'Пока нет предстоящих записей' : 'Пока нет опубликованных матчей'}</p>
              <p className="mt-1 text-sm leading-6 text-white/40">{view === 'registered' ? 'Запишись на матч в общей афише — он появится здесь. Список виден только тебе.' : 'Можешь предложить матч. Он появится здесь после независимой проверки и включения публикации взрослым оператором.'}</p>
              {view === 'registered' ? (
                <button type="button" onClick={() => setView('browse')} className="mt-4 inline-flex items-center gap-2 rounded-full bg-spark-500 px-4 py-2.5 text-xs font-bold text-white"><Search className="h-4 w-4" /> Найти матч</button>
              ) : (
                <button type="button" onClick={() => setView('create')} className="mt-4 inline-flex items-center gap-2 rounded-full bg-spark-500 px-4 py-2.5 text-xs font-bold text-white"><Plus className="h-4 w-4" /> Создать матч</button>
              )}
            </div>
          )}
          {!loading && matches.length > 0 && visibleMatches.length === 0 && (
            <div className="mt-6 rounded-3xl border border-dashed border-white/15 p-10 text-center">
              <Search className="mx-auto h-8 w-8 text-white/30" />
              <p className="mt-3 font-semibold text-white/70">Ничего не найдено</p>
              <p className="mt-1 text-sm text-white/40">Измени запрос или выбери другой вид спорта.</p>
              <button type="button" onClick={() => { setSearch(''); setFilter(''); }} className="mt-4 rounded-full border border-white/15 px-4 py-2 text-xs font-semibold text-white/70 hover:bg-white/5">Сбросить фильтры</button>
            </div>
          )}
          {!loading && visibleMatches.length > 0 && <div className="mt-5 grid gap-4 lg:grid-cols-2">{visibleMatches.map((match) => (
            <MatchCard
              key={match.id}
              match={match}
              busy={busyMatch === match.id}
              interest={interestByMatchId[match.id] ?? { match_id: match.id, positive_count: 0, negative_count: 0, my_vote: null }}
              interestBusy={Boolean(busyInterestMatchId)}
              onToggle={toggleRegistration}
              onInterestChange={changeMatchInterest}
              onCommentCountChange={updateCommentCount}
              onOrphanedPhotoAdded={addOrphanedPhotoPath}
            />
          ))}</div>}
          <p className="mt-8 border-t border-white/10 pt-4 text-xs leading-5 text-white/35">Площадка: Москва. Запись и комментарии доступны только для опубликованных проверенных матчей. Личные контакты и точные адреса не публикуются.</p>
        </>
      )}

      {view === 'create' && <div className="mt-5"><MatchSubmissionForm onSubmitted={submitted} onCancel={() => setView('browse')} onOrphanedPhotoAdded={addOrphanedPhotoPath} onOrphanedPhotoResolved={removeOrphanedPhotoPath} /></div>}

      {view === 'mine' && (
        <div className="mt-5">
          {loading ? <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div> : <MyMatches
            rows={mine}
            notifications={matchNotifications}
            busyId={busySubmissionId}
            notificationBusyId={notificationBusyId}
            onCancel={withdrawPendingMatch}
            onCancelPublished={cancelPublishedMatch}
            onMarkNotificationRead={markNotificationRead}
          />}
        </div>
      )}
    </section>
  );
}
