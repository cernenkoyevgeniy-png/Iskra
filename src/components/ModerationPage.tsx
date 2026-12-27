import { useCallback, useEffect, useRef, useState } from 'react';
import { AlertCircle, Loader2, ShieldCheck, RefreshCw, History, Flag, ImagePlus, Check, XCircle } from 'lucide-react';
import MatchMediaImage from '@/components/MatchMediaImage';
import AccountSafetyPanel from '@/components/AccountSafetyPanel';
import { supabase } from '@/lib/supabase';

type StaffRole = 'operator' | 'appeal_reviewer' | 'none' | 'conflict';

type ReportRow = {
  id: string;
  reporter_id: string;
  reported_id: string;
  reason: string;
  status: 'new' | 'reviewing' | 'resolved' | 'dismissed' | 'open';
  created_at: string;
  moderator_id: string | null;
  resolved_at: string | null;
  moderator_note: string | null;
  reporter_nick: string | null;
  reported_nick: string | null;
};

type ModerationLogRow = {
  id: string;
  report_id: string;
  moderator_id: string | null;
  action: string;
  previous_status: string | null;
  new_status: string | null;
  note: string | null;
  created_at: string;
  match_title?: string;
  kind?: 'user' | 'comment' | 'match';
};

type MatchImageReviewRow = {
  comment_id: string;
  match_id: string;
  match_title: string;
  author_nickname: string;
  body: string;
  image_path: string;
  created_at: string;
};

type MatchImageCleanupRow = {
  image_path: string;
  comment_id: string | null;
  requested_at: string;
};

type MatchCommentReportRow = {
  report_id: string;
  comment_id: string | null;
  comment_exists: boolean;
  comment_image_path: string | null;
  comment_image_cleanup_allowed: boolean;
  comment_image_cleaned_at: string | null;
  match_id: string;
  match_title: string;
  comment_author_id: string | null;
  author_nickname: string;
  comment_body: string;
  reporter_nickname: string;
  reason: 'spam' | 'harassment' | 'personal_data' | 'inappropriate' | 'other';
  details: string | null;
  status: 'new' | 'reviewing' | 'resolved' | 'dismissed';
  created_at: string;
  moderator_note: string | null;
};

type MessageReportRow = {
  report_id: string;
  message_type: 'direct' | 'group';
  message_id: string;
  group_id: string | null;
  author_nickname: string;
  message_body: string;
  reason: 'spam' | 'harassment' | 'personal_data' | 'threat' | 'inappropriate' | 'other';
  details: string | null;
  status: 'new' | 'reviewing' | 'resolved' | 'dismissed';
  created_at: string;
  moderator_note: string | null;
};

type MatchReportRow = {
  report_id: string;
  match_id: string | null;
  match_title: string;
  organizer_name: string;
  reporter_nickname: string;
  reason: 'unsafe_location' | 'misleading' | 'personal_data' | 'spam' | 'inappropriate' | 'other';
  details: string | null;
  status: 'new' | 'reviewing' | 'resolved' | 'dismissed';
  created_at: string;
  moderator_note: string | null;
  match_status: string | null;
};

const statuses = [
  { value: 'new', label: 'Новая' },
  { value: 'reviewing', label: 'На проверке' },
  { value: 'resolved', label: 'Решена' },
  { value: 'dismissed', label: 'Отклонена' },
] as const;

const commentReportReasonLabel: Record<MatchCommentReportRow['reason'], string> = {
  spam: 'Спам',
  harassment: 'Оскорбления или травля',
  personal_data: 'Личные данные или контакты',
  inappropriate: 'Неподходящий контент',
  other: 'Другая причина',
};

const matchReportReasonLabel: Record<MatchReportRow['reason'], string> = {
  unsafe_location: 'Небезопасная площадка или обстоятельства',
  misleading: 'Недостоверная информация',
  personal_data: 'Личные данные или контакты',
  spam: 'Спам',
  inappropriate: 'Неподходящий контент',
  other: 'Другая причина',
};

const statusLabel = (value: string | null) =>
  value === 'open'
    ? 'Новая'
    : statuses.find((status) => status.value === value)?.label ?? value ?? '—';

export default function ModerationPage() {
  const [view, setView] = useState<'reports' | 'history' | 'match_images' | 'match_comment_reports' | 'match_reports' | 'message_reports' | 'account_safety'>('reports');
  const [staffRole, setStaffRole] = useState<StaffRole | null>(null);
  const [staffRoleLoading, setStaffRoleLoading] = useState(true);
  const [staffRoleCheckFailed, setStaffRoleCheckFailed] = useState(false);
  const [reports, setReports] = useState<ReportRow[]>([]);
  const [history, setHistory] = useState<ModerationLogRow[]>([]);
  const [matchImages, setMatchImages] = useState<MatchImageReviewRow[]>([]);
  const [rejectedImageCleanup, setRejectedImageCleanup] = useState<MatchImageCleanupRow[]>([]);
  const [rejectedImageCleanupLoading, setRejectedImageCleanupLoading] = useState(false);
  const [rejectedImageCleanupError, setRejectedImageCleanupError] = useState<string | null>(null);
  const [matchCommentReports, setMatchCommentReports] = useState<MatchCommentReportRow[]>([]);
  const [matchCommentReportsLoading, setMatchCommentReportsLoading] = useState(false);
  const [matchCommentReportsError, setMatchCommentReportsError] = useState<string | null>(null);
  const [matchCommentReportNotes, setMatchCommentReportNotes] = useState<Record<string, string>>({});
  const [matchReports, setMatchReports] = useState<MatchReportRow[]>([]);
  const [matchReportsLoading, setMatchReportsLoading] = useState(false);
  const [matchReportsError, setMatchReportsError] = useState<string | null>(null);
  const [matchReportNotes, setMatchReportNotes] = useState<Record<string, string>>({});
  const [messageReports, setMessageReports] = useState<MessageReportRow[]>([]);
  const [messageReportsLoading, setMessageReportsLoading] = useState(false);
  const [messageReportsError, setMessageReportsError] = useState<string | null>(null);
  const [messageReportNotes, setMessageReportNotes] = useState<Record<string, string>>({});
  const [matchImagesLoading, setMatchImagesLoading] = useState(false);
  const [matchImagesError, setMatchImagesError] = useState<string | null>(null);
  const [matchImageNotes, setMatchImageNotes] = useState<Record<string, string>>({});
  const [filter, setFilter] = useState('new');
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(true);
  const [historyLoading, setHistoryLoading] = useState(false);
  const [saving, setSaving] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [historyError, setHistoryError] = useState<string | null>(null);
  const [historyNotice, setHistoryNotice] = useState<string | null>(null);
  const filterRef = useRef(filter);
  const reportsRequestId = useRef(0);
  const historyRequestId = useRef(0);
  filterRef.current = filter;

  useEffect(() => {
    let active = true;
    let inFlight = false;
    const refreshStaffRole = async () => {
      if (!active || inFlight) return;
      inFlight = true;
      try {
        const { data, error: roleError } = await supabase.rpc('get_my_safety_role');
        if (roleError) throw roleError;
        if (!active) return;
        const role = data as StaffRole;
        setStaffRole(role === 'operator' || role === 'appeal_reviewer' || role === 'conflict' ? role : 'none');
        setStaffRoleCheckFailed(false);
      } catch {
        if (active) {
          setStaffRoleCheckFailed(true);
          setStaffRole('none');
        }
      } finally {
        inFlight = false;
        if (active) setStaffRoleLoading(false);
      }
    };

    void refreshStaffRole();
    const timer = window.setInterval(() => {
      if (document.visibilityState !== 'hidden') void refreshStaffRole();
    }, 15000);
    window.addEventListener('focus', refreshStaffRole);
    return () => {
      active = false;
      window.clearInterval(timer);
      window.removeEventListener('focus', refreshStaffRole);
    };
  }, []);

  useEffect(() => {
    if (staffRole === 'appeal_reviewer') setView('account_safety');
    else if (staffRole === 'operator' && view === 'account_safety') setView('reports');
  }, [staffRole, view]);

  useEffect(() => {
    if (staffRole === 'operator') return;
    setReports([]);
    setHistory([]);
    setMatchImages([]);
    setRejectedImageCleanup([]);
    setMatchCommentReports([]);
    setMatchReports([]);
    setMessageReports([]);
  }, [staffRole]);

  const load = useCallback(async () => {
    const requestId = ++reportsRequestId.current;
    const selectedFilter = filterRef.current;
    setLoading(true);
    setError(null);
    try {
      const { data, error: rpcError } = await supabase.rpc('list_reports', {
        p_status: selectedFilter === 'all' ? null : selectedFilter,
      });
      if (requestId !== reportsRequestId.current) return;
      if (rpcError) {
        setError(rpcError.message);
        setReports([]);
      } else {
        setReports((data ?? []) as ReportRow[]);
      }
    } catch (cause) {
      if (requestId === reportsRequestId.current) {
        setError(cause instanceof Error ? cause.message : 'Не удалось загрузить жалобы.');
        setReports([]);
      }
    } finally {
      if (requestId === reportsRequestId.current) setLoading(false);
    }
  }, []);

  const loadMatchImages = useCallback(async () => {
    setMatchImagesLoading(true);
    setMatchImagesError(null);
    try {
      const { data, error: rpcError } = await supabase.rpc('list_pending_match_comment_images');
      if (rpcError) throw rpcError;
      setMatchImages((data ?? []) as MatchImageReviewRow[]);
    } catch (cause) {
      setMatchImagesError(cause instanceof Error ? cause.message : 'Не удалось загрузить фото на проверку.');
      setMatchImages([]);
    } finally {
      setMatchImagesLoading(false);
    }
  }, []);

  const loadRejectedImageCleanup = useCallback(async () => {
    setRejectedImageCleanupLoading(true);
    setRejectedImageCleanupError(null);
    try {
      const { data, error: rpcError } = await supabase.rpc('list_rejected_match_image_cleanup');
      if (rpcError) throw rpcError;
      setRejectedImageCleanup((data ?? []) as MatchImageCleanupRow[]);
    } catch (cause) {
      setRejectedImageCleanupError(cause instanceof Error ? cause.message : 'Не удалось загрузить очередь очистки фото.');
      setRejectedImageCleanup([]);
    } finally {
      setRejectedImageCleanupLoading(false);
    }
  }, []);

  const loadMatchCommentReports = useCallback(async () => {
    setMatchCommentReportsLoading(true);
    setMatchCommentReportsError(null);
    try {
      const { data, error: rpcError } = await supabase.rpc('list_match_comment_reports', { p_status: null });
      if (rpcError) throw rpcError;
      setMatchCommentReports((data ?? []) as MatchCommentReportRow[]);
    } catch (cause) {
      setMatchCommentReportsError(cause instanceof Error ? cause.message : 'Не удалось загрузить жалобы на комментарии.');
      setMatchCommentReports([]);
    } finally {
      setMatchCommentReportsLoading(false);
    }
  }, []);

  const loadMatchReports = useCallback(async () => {
    setMatchReportsLoading(true);
    setMatchReportsError(null);
    try {
      const { data, error: rpcError } = await supabase.rpc('list_match_reports', { p_status: null });
      if (rpcError) throw rpcError;
      setMatchReports((data ?? []) as MatchReportRow[]);
    } catch (cause) {
      setMatchReportsError(cause instanceof Error ? cause.message : 'Не удалось загрузить жалобы на матчи.');
      setMatchReports([]);
    } finally {
      setMatchReportsLoading(false);
    }
  }, []);

  const loadMessageReports = useCallback(async () => {
    setMessageReportsLoading(true);
    setMessageReportsError(null);
    try {
      const { data, error: rpcError } = await supabase.rpc('list_message_reports', { p_status: null });
      if (rpcError) throw rpcError;
      setMessageReports((data ?? []) as MessageReportRow[]);
    } catch (cause) {
      setMessageReportsError(cause instanceof Error
        ? cause.message
        : 'Очередь сообщений доступна только назначенному взрослому оператору.');
      setMessageReports([]);
    } finally {
      setMessageReportsLoading(false);
    }
  }, []);

  const loadHistory = useCallback(async () => {
    const requestId = ++historyRequestId.current;
    setHistoryLoading(true);
    setHistoryError(null);
    setHistoryNotice(null);
    try {
      const [userLogsResult, commentLogsResult, matchLogsResult] = await Promise.all([
        supabase
          .from('report_logs')
          .select('id, report_id, moderator_id, action, previous_status, new_status, note, created_at')
          .order('created_at', { ascending: false })
          .limit(100),
        supabase.rpc('list_match_comment_report_logs'),
        supabase.rpc('list_match_report_logs'),
      ]);

      if (requestId !== historyRequestId.current) return;
      if (userLogsResult.error) throw userLogsResult.error;

      const userLogs = (userLogsResult.data ?? []) as ModerationLogRow[];
      const commentLogs = commentLogsResult.error
        ? []
        : ((commentLogsResult.data ?? []) as Array<Omit<ModerationLogRow, 'id' | 'kind'> & { report_id: string; match_title: string }>)
          .map((entry) => ({
            ...entry,
            id: 'comment:' + entry.report_id + ':' + entry.created_at + ':' + entry.action,
            kind: 'comment' as const,
          }));
      const matchLogs = matchLogsResult.error
        ? []
        : ((matchLogsResult.data ?? []) as Array<Omit<ModerationLogRow, 'id' | 'kind'> & { report_id: string; match_title: string }>)
          .map((entry) => ({
            ...entry,
            id: 'match:' + entry.report_id + ':' + entry.created_at + ':' + entry.action,
            kind: 'match' as const,
          }));

      if (commentLogsResult.error || matchLogsResult.error) {
        setHistoryNotice('Часть спортивной истории доступна только назначенному и проверенному взрослому оператору.');
      }
      setHistory([...userLogs, ...commentLogs, ...matchLogs].sort((a, b) =>
        b.created_at.localeCompare(a.created_at)
      ).slice(0, 100));
    } catch (cause) {
      if (requestId === historyRequestId.current) {
        setHistoryError(cause instanceof Error ? cause.message : 'Не удалось загрузить историю модерации.');
        setHistory([]);
      }
    } finally {
      if (requestId === historyRequestId.current) setHistoryLoading(false);
    }
  }, []);

  useEffect(() => {
    if (staffRole !== 'operator') return;
    void load();
    return () => {
      reportsRequestId.current += 1;
      historyRequestId.current += 1;
    };
  }, [filter, load, staffRole]);
  useEffect(() => {
    if (staffRole !== 'operator') {
      historyRequestId.current += 1;
      return;
    }
    if (view === 'history') void loadHistory();
    else historyRequestId.current += 1;
    if (view === 'match_images') {
      void loadMatchImages();
      void loadRejectedImageCleanup();
    }
    if (view === 'match_comment_reports') void loadMatchCommentReports();
    if (view === 'match_reports') void loadMatchReports();
    if (view === 'message_reports') void loadMessageReports();
  }, [view, loadHistory, loadMatchImages, loadRejectedImageCleanup, loadMatchCommentReports, loadMatchReports, loadMessageReports, staffRole]);

  const refreshCurrentView = () => {
    if (staffRole !== 'operator') return;
    if (view === 'history') void loadHistory();
    else if (view === 'match_images') {
      void loadMatchImages();
      void loadRejectedImageCleanup();
    }
    else if (view === 'match_comment_reports') void loadMatchCommentReports();
    else if (view === 'match_reports') void loadMatchReports();
    else if (view === 'message_reports') void loadMessageReports();
    else void load();
  };

  const removeRejectedImageAndConfirm = async (path: string) => {
    const { error: storageError } = await supabase.storage.from('match-media').remove([path]);
    // The confirmation RPC checks storage.objects itself. This also handles an
    // ambiguous network failure where Storage deleted the object but the response
    // was lost: it can mark the item only when the object is truly absent.
    const { error: markError } = await supabase.rpc('mark_rejected_match_image_cleaned', {
      p_image_path: path,
    });
    if (markError) {
      const storageMessage = storageError ? storageError.message + '. ' : '';
      throw new Error(storageMessage + markError.message);
    }
  };

  const cleanupRejectedMatchImage = async (row: MatchImageCleanupRow) => {
    if (saving) return;
    setSaving(row.image_path);
    setRejectedImageCleanupError(null);
    try {
      await removeRejectedImageAndConfirm(row.image_path);
      await loadRejectedImageCleanup();
    } catch (cause) {
      await loadRejectedImageCleanup();
      setRejectedImageCleanupError(cause instanceof Error ? cause.message : 'Не удалось очистить отклонённое фото.');
    } finally {
      setSaving(null);
    }
  };

  const reviewMatchImage = async (row: MatchImageReviewRow, decision: 'approved' | 'rejected') => {
    setSaving(row.comment_id);
    setMatchImagesError(null);
    try {
      const { error: rpcError } = await supabase.rpc('review_match_comment_image', {
        p_comment_id: row.comment_id,
        p_decision: decision,
        p_note: matchImageNotes[row.comment_id]?.trim() || null,
      });
      if (rpcError) throw rpcError;
      if (decision === 'rejected') {
        let cleanupFailure: string | null = null;
        try {
          await removeRejectedImageAndConfirm(row.image_path);
        } catch (cause) {
          cleanupFailure = 'Фото отклонено; файл добавлен в очередь повторной очистки. ' +
            (cause instanceof Error ? cause.message : '');
        }
        await loadRejectedImageCleanup();
        if (cleanupFailure) setRejectedImageCleanupError(cleanupFailure);
      }
      await loadMatchImages();
    } catch (cause) {
      setMatchImagesError(cause instanceof Error ? cause.message : 'Не удалось сохранить решение по фото.');
    } finally {
      setSaving(null);
    }
  };

  const reviewMatchCommentReport = async (report: MatchCommentReportRow, status: string, removeComment = false) => {
    setSaving(report.report_id);
    setMatchCommentReportsError(null);
    try {
      const { error: rpcError } = await supabase.rpc('review_match_comment_report', {
        p_report_id: report.report_id,
        p_new_status: status,
        p_note: matchCommentReportNotes[report.report_id]?.trim() || null,
        p_remove_comment: removeComment,
      });
      if (rpcError) throw rpcError;

      if (removeComment && report.comment_image_path) {
        const { error: storageError } = await supabase.storage
          .from('match-media')
          .remove([report.comment_image_path]);
        const { error: markError } = await supabase.rpc('mark_match_comment_report_image_cleaned', {
          p_report_id: report.report_id,
        });
        if (markError) {
          await loadMatchCommentReports();
          const storageMessage = storageError ? storageError.message + '. ' : '';
          throw new Error(storageMessage + 'Фото осталось в очереди очистки: ' + markError.message);
        }
      }

      await loadMatchCommentReports();
      if (view === 'history') await loadHistory();
    } catch (cause) {
      setMatchCommentReportsError(cause instanceof Error ? cause.message : 'Не удалось сохранить решение по жалобе.');
    } finally {
      setSaving(null);
    }
  };

  const cleanupMatchCommentReportImage = async (report: MatchCommentReportRow) => {
    if (!report.comment_image_cleanup_allowed || !report.comment_image_path || saving) return;
    setSaving(report.report_id);
    setMatchCommentReportsError(null);
    try {
      const { error: storageError } = await supabase.storage
        .from('match-media')
        .remove([report.comment_image_path]);

      const { error: markError } = await supabase.rpc('mark_match_comment_report_image_cleaned', {
        p_report_id: report.report_id,
      });
      if (markError) {
        const storageMessage = storageError ? storageError.message + '. ' : '';
        throw new Error(storageMessage + markError.message);
      }
      await loadMatchCommentReports();
    } catch (cause) {
      setMatchCommentReportsError(cause instanceof Error ? cause.message : 'Не удалось очистить фото из хранилища.');
    } finally {
      setSaving(null);
    }
  };

  const reviewMessageReport = async (
    report: MessageReportRow,
    status: 'reviewing' | 'resolved' | 'dismissed',
    removeMessage = false,
  ) => {
    if (removeMessage && !window.confirm('Удалить исходное сообщение из переписки? Снимок для рассмотрения жалобы останется в закрытой очереди.')) return;
    setSaving(report.report_id);
    setMessageReportsError(null);
    try {
      const { error: rpcError } = await supabase.rpc('review_message_report', {
        p_report_id: report.report_id,
        p_new_status: status,
        p_note: messageReportNotes[report.report_id]?.trim() || null,
        p_remove_message: removeMessage,
      });
      if (rpcError) throw rpcError;
      await loadMessageReports();
    } catch (cause) {
      setMessageReportsError(cause instanceof Error ? cause.message : 'Не удалось сохранить решение по жалобе.');
    } finally {
      setSaving(null);
    }
  };

  const reviewMatchReport = async (
    report: MatchReportRow,
    status: 'reviewing' | 'resolved' | 'dismissed',
    unpublishMatch = false,
  ) => {
    if (unpublishMatch && !window.confirm('Снять этот матч с публикации? Все записи будут отменены, участники получат уведомление.')) return;
    setSaving(report.report_id);
    setMatchReportsError(null);
    try {
      const { error: rpcError } = await supabase.rpc('review_match_report', {
        p_report_id: report.report_id,
        p_new_status: status,
        p_note: matchReportNotes[report.report_id]?.trim() || null,
        p_unpublish_match: unpublishMatch,
      });
      if (rpcError) throw rpcError;
      await loadMatchReports();
      if (view === 'history') await loadHistory();
    } catch (cause) {
      setMatchReportsError(cause instanceof Error ? cause.message : 'Не удалось сохранить решение по жалобе на матч.');
    } finally {
      setSaving(null);
    }
  };

  const updateStatus = async (report: ReportRow, status: string) => {
    setSaving(report.id);
    setError(null);
    try {
      const { error: rpcError } = await supabase.rpc('update_report_status', {
        p_report_id: report.id,
        p_new_status: status,
        p_note: notes[report.id]?.trim() || null,
      });
      if (rpcError) {
        setError(rpcError.message);
      } else {
        await load();
        // Keep the audit panel fresh when a decision is made from the reports view.
        if (view === 'history') await loadHistory();
      }
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Не удалось обновить статус жалобы.');
    } finally {
      setSaving(null);
    }
  };

  if (staffRoleLoading) {
    return (
      <section className="iskra-page mx-auto max-w-5xl px-5 py-8 sm:px-6">
        <p className="text-sm text-white/60">Проверяем полномочия сотрудника безопасности…</p>
      </section>
    );
  }

  if (staffRole !== 'operator' && staffRole !== 'appeal_reviewer') {
    return (
      <section className="iskra-page mx-auto max-w-5xl px-5 py-8 sm:px-6">
        <h1 className="font-display text-2xl font-extrabold">Доступ к модерации закрыт</h1>
        <p role={staffRoleCheckFailed ? 'alert' : 'status'} className="mt-2 text-sm text-white/50">
          {staffRole === 'conflict'
            ? 'У аккаунта обнаружены несовместимые роли. Владелец базы должен исправить назначения.'
            : staffRoleCheckFailed
              ? 'Не удалось подтвердить полномочия на сервере. Доступ остаётся закрытым; проверка автоматически повторится при возвращении на вкладку и через 15 секунд.'
              : 'Для аккаунта не найдено действующее назначение взрослого сотрудника безопасности.'}
        </p>
      </section>
    );
  }

  return (
    <section className="iskra-page mx-auto max-w-5xl px-5 py-8 sm:px-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <div className="flex items-center gap-2">
            <ShieldCheck className="h-6 w-6 text-spark-300" />
            <h1 className="font-display text-2xl font-extrabold tracking-tight">Модерация</h1>
          </div>
          <p className="mt-1 text-sm text-white/50">
            {staffRole === 'operator'
              ? 'Оператор безопасности: жалобы, события, сообщения и проверки.'
              : 'Независимый рецензент: доступ только к отдельной очереди апелляций.'}
          </p>
        </div>
        {view !== 'account_safety' && (
          <button
            onClick={refreshCurrentView}
            disabled={view === 'reports' ? loading : view === 'history' ? historyLoading : view === 'match_comment_reports' ? matchCommentReportsLoading : view === 'match_reports' ? matchReportsLoading : matchImagesLoading}
            className="inline-flex items-center gap-2 rounded-full border border-white/15 px-4 py-2 text-sm text-white/80 disabled:opacity-50"
          >
            <RefreshCw className="h-4 w-4" /> Обновить
          </button>
        )}
      </div>

      <div className="mt-6 flex flex-wrap gap-2" role="tablist" aria-label="Раздел модерации">
        {staffRole === 'operator' && (
          <>

        <button
          type="button"
          role="tab"
          aria-selected={view === 'reports'}
          onClick={() => setView('reports')}
          className={`inline-flex items-center gap-2 rounded-full border px-4 py-2 text-sm ${view === 'reports' ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
        >
          <Flag className="h-4 w-4" /> Жалобы
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={view === 'history'}
          onClick={() => setView('history')}
          className={`inline-flex items-center gap-2 rounded-full border px-4 py-2 text-sm ${view === 'history' ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
        >
          <History className="h-4 w-4" /> История решений
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={view === 'match_images'}
          onClick={() => setView('match_images')}
          className={`inline-flex items-center gap-2 rounded-full border px-4 py-2 text-sm ${view === 'match_images' ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
        >
          <ImagePlus className="h-4 w-4" /> Фото комментариев
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={view === 'match_reports'}
          onClick={() => setView('match_reports')}
          className={`inline-flex items-center gap-2 rounded-full border px-4 py-2 text-sm ${view === 'match_reports' ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
        >
          <Flag className="h-4 w-4" /> Жалобы на матчи
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={view === 'match_comment_reports'}
          onClick={() => setView('match_comment_reports')}
          className={`inline-flex items-center gap-2 rounded-full border px-4 py-2 text-sm ${view === 'match_comment_reports' ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
        >
          <Flag className="h-4 w-4" /> Жалобы на комментарии
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={view === 'message_reports'}
          onClick={() => setView('message_reports')}
          className={`inline-flex items-center gap-2 rounded-full border px-4 py-2 text-sm ${view === 'message_reports' ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
        >
          <Flag className="h-4 w-4" /> Жалобы на сообщения
        </button>
          </>
        )}
        <button
          type="button"
          role="tab"
          aria-selected={view === 'account_safety'}
          onClick={() => setView('account_safety')}
          className={`inline-flex items-center gap-2 rounded-full border px-4 py-2 text-sm ${view === 'account_safety' ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
        >
          <ShieldCheck className="h-4 w-4" /> Безопасность аккаунтов
        </button>
      </div>

      {view === 'reports' && (
        <>
          <div className="mt-5 flex flex-wrap gap-2">
            {[{ value: 'new', label: 'Новые' }, { value: 'reviewing', label: 'На проверке' }, { value: 'resolved', label: 'Решённые' }, { value: 'dismissed', label: 'Отклонённые' }, { value: 'all', label: 'Все' }].map((item) => (
              <button
                key={item.value}
                onClick={() => setFilter(item.value)}
                className={`rounded-full border px-3.5 py-2 text-sm ${filter === item.value ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}
              >
                {item.label}
              </button>
            ))}
          </div>

          {error && <div role="alert" className="mt-5 flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200"><AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />{error}</div>}
          {loading && <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>}
          {!loading && !error && reports.length === 0 && <p className="mt-10 text-center text-sm text-white/45">Жалоб в этой категории нет.</p>}

          <div className="mt-5 space-y-3">
            {reports.map((report) => (
              <article key={report.id} className="rounded-2xl border border-white/10 bg-ink-900/60 p-4 sm:p-5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="rounded-full bg-white/10 px-3 py-1 text-xs text-white/75">{statusLabel(report.status)}</span>
                  <time className="text-xs text-white/40">{new Date(report.created_at).toLocaleString('ru-RU')}</time>
                </div>
                <p className="mt-3 text-sm text-white/90">{report.reason}</p>
                <div className="mt-2 grid gap-1 text-xs text-white/50 sm:grid-cols-2">
                  <p>Отправитель: {report.reporter_nick ?? 'Профиль недоступен'}</p>
                  <p>На пользователя: {report.reported_nick ?? 'Профиль недоступен'}</p>
                </div>
                <label className="mt-4 block text-xs text-white/55">
                  Заметка модератора
                  <textarea
                    value={notes[report.id] ?? report.moderator_note ?? ''}
                    onChange={(e) => setNotes((p) => ({ ...p, [report.id]: e.target.value }))}
                    maxLength={1000}
                    rows={2}
                    className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2 text-sm text-white outline-none focus:border-spark-500/60"
                    placeholder="Краткое обоснование решения"
                  />
                </label>
                <div className="mt-3 flex flex-wrap gap-2">
                  {statuses.filter((status) => status.value !== report.status).map((status) => (
                    <button
                      key={status.value}
                      disabled={saving === report.id}
                      onClick={() => void updateStatus(report, status.value)}
                      className="rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/80 hover:bg-white/10 disabled:opacity-40"
                    >
                      {saving === report.id ? 'Сохранение…' : status.label}
                    </button>
                  ))}
                </div>
              </article>
            ))}
          </div>
        </>
      )}

      {view === 'match_images' && (
        <div className="mt-5">
          <p className="mb-4 text-sm leading-6 text-white/50">Фотографии из комментариев не отображаются другим участникам, пока назначенный взрослый оператор не проверит их.</p>
          {matchImagesError && <p role="alert" className="mb-4 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200">{matchImagesError}</p>}
          {matchImagesLoading && <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>}
          {!matchImagesLoading && !matchImagesError && matchImages.length === 0 && <p className="mt-10 text-center text-sm text-white/45">Нет фотографий, ожидающих проверки.</p>}
          <div className="space-y-4">
            {matchImages.map((row) => (
              <article key={row.comment_id} className="rounded-2xl border border-white/10 bg-ink-900/60 p-4 sm:p-5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="text-sm font-bold text-white">{row.match_title}</p>
                  <time className="text-xs text-white/40">{new Date(row.created_at).toLocaleString('ru-RU', { timeZone: 'Europe/Moscow' })}</time>
                </div>
                <p className="mt-2 text-xs text-white/50">Автор: {row.author_nickname}</p>
                <p className="mt-2 whitespace-pre-wrap text-sm text-white/75">{row.body}</p>
                <MatchMediaImage path={row.image_path} alt="Фото из комментария на проверке" className="mt-4 aspect-[4/3] max-w-lg rounded-xl bg-white/[0.03]" />
                <label className="mt-4 block text-xs text-white/55">Заметка модератора
                  <textarea rows={2} maxLength={500} value={matchImageNotes[row.comment_id] ?? ''} onChange={(e) => setMatchImageNotes((prev) => ({ ...prev, [row.comment_id]: e.target.value }))} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2 text-sm text-white outline-none focus:border-spark-500/60" placeholder="Необязательно" />
                </label>
                <div className="mt-4 flex flex-wrap gap-2">
                  <button type="button" disabled={saving === row.comment_id} onClick={() => void reviewMatchImage(row, 'approved')} className="inline-flex items-center gap-2 rounded-full bg-emerald-600 px-4 py-2.5 text-xs font-bold text-white disabled:opacity-40">
                    <Check className="h-3.5 w-3.5" /> Одобрить фото
                  </button>
                  <button type="button" disabled={saving === row.comment_id} onClick={() => void reviewMatchImage(row, 'rejected')} className="inline-flex items-center gap-2 rounded-full border border-rose-400/30 px-4 py-2.5 text-xs font-bold text-rose-200 disabled:opacity-40">
                    <XCircle className="h-3.5 w-3.5" /> Отклонить фото
                  </button>
                </div>
              </article>
            ))}
          </div>

          <section className="mt-8 rounded-2xl border border-amber-300/20 bg-amber-300/[0.035] p-4 sm:p-5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h3 className="text-sm font-bold text-amber-100">Очередь очистки отклонённых фото</h3>
              <span className="text-xs text-white/45">{rejectedImageCleanup.length} ожидают очистки</span>
            </div>
            <p className="mt-2 text-xs leading-5 text-white/50">Если Storage не удалил отклонённый файл, его путь сохраняется здесь. Очистку можно безопасно повторить после обновления страницы.</p>
            {rejectedImageCleanupError && <p role="alert" className="mt-3 text-xs text-rose-200">{rejectedImageCleanupError}</p>}
            {rejectedImageCleanupLoading && <div className="flex justify-center py-5"><Loader2 className="h-5 w-5 animate-spin text-white/50" /></div>}
            {!rejectedImageCleanupLoading && rejectedImageCleanup.length === 0 && <p className="mt-4 text-xs text-white/40">Очередь пуста.</p>}
            <div className="mt-3 space-y-2">
              {rejectedImageCleanup.map((item) => (
                <div key={item.image_path} className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-white/10 bg-ink-950/60 p-3">
                  <div>
                    <p className="text-xs font-semibold text-white/80">Фото отклонено · комментарий {item.comment_id?.slice(0, 8) ?? 'уже удалён'}</p>
                    <time className="mt-1 block text-[10px] text-white/40">{new Date(item.requested_at).toLocaleString('ru-RU', { timeZone: 'Europe/Moscow' })}</time>
                  </div>
                  <button
                    type="button"
                    disabled={saving === item.image_path || Boolean(saving)}
                    onClick={() => void cleanupRejectedMatchImage(item)}
                    className="rounded-full border border-amber-300/30 px-3 py-2 text-xs font-semibold text-amber-100 disabled:opacity-40"
                  >
                    {saving === item.image_path ? 'Очистка…' : 'Повторить очистку'}
                  </button>
                </div>
              ))}
            </div>
          </section>
        </div>
      )}

      {view === 'match_comment_reports' && (
        <div className="mt-5">
          <p className="mb-4 text-sm leading-6 text-white/50">Здесь показываются снимки комментариев на момент жалобы. Очередь доступна только назначенному и проверенному взрослому оператору.</p>
          {matchCommentReportsError && <p role="alert" className="mb-4 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200">{matchCommentReportsError}</p>}
          {matchCommentReportsLoading && <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>}
          {!matchCommentReportsLoading && !matchCommentReportsError && matchCommentReports.length === 0 && <p className="mt-10 text-center text-sm text-white/45">Жалоб на комментарии нет.</p>}
          <div className="space-y-4">
            {matchCommentReports.map((report) => (
              <article key={report.report_id} className="rounded-2xl border border-white/10 bg-ink-900/60 p-4 sm:p-5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="rounded-full bg-white/10 px-3 py-1 text-xs text-white/75">{statusLabel(report.status)}</span>
                  <time className="text-xs text-white/40">{new Date(report.created_at).toLocaleString('ru-RU', { timeZone: 'Europe/Moscow' })}</time>
                </div>
                <p className="mt-3 text-sm font-bold text-white">{report.match_title}</p>
                <p className="mt-1 text-xs text-white/50">Автор: {report.author_nickname} · Жалобу отправил: {report.reporter_nickname}</p>
                <p className="mt-3 rounded-xl bg-ink-950/80 p-3 whitespace-pre-wrap break-words text-sm text-white/80">{report.comment_body}</p>
                <p className="mt-3 text-xs text-amber-200/80">Причина: {commentReportReasonLabel[report.reason]}</p>
                {report.details && <p className="mt-2 whitespace-pre-wrap text-sm text-white/60">Пояснение: {report.details}</p>}
                {report.comment_image_path && !report.comment_image_cleaned_at && <MatchMediaImage path={report.comment_image_path} alt="Фото из жалобы на комментарий" className="mt-3 aspect-[4/3] max-w-lg rounded-xl bg-white/[0.03]" />}
                {!report.comment_exists && <p className="mt-2 text-xs text-white/40">Исходный комментарий уже удалён; сохранён снимок для аудита.</p>}
                {report.comment_image_cleaned_at && <p className="mt-2 text-xs text-emerald-200/75">Фото удалено из закрытого хранилища</p>}
                <label className="mt-4 block text-xs text-white/55">Заметка модератора
                  <textarea rows={2} maxLength={500} value={matchCommentReportNotes[report.report_id] ?? report.moderator_note ?? ''} onChange={(event) => setMatchCommentReportNotes((prev) => ({ ...prev, [report.report_id]: event.target.value }))} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2 text-sm text-white outline-none focus:border-spark-500/60" placeholder="Краткое обоснование решения" />
                </label>
                <div className="mt-4 flex flex-wrap gap-2">
                  {report.status !== 'reviewing' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMatchCommentReport(report, 'reviewing')} className="rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/75 disabled:opacity-40">На проверке</button>}
                  {report.status !== 'resolved' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMatchCommentReport(report, 'resolved')} className="rounded-full border border-emerald-400/30 px-3 py-2 text-xs font-semibold text-emerald-200 disabled:opacity-40">Закрыть без удаления</button>}
                  {report.status !== 'dismissed' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMatchCommentReport(report, 'dismissed')} className="rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/75 disabled:opacity-40">Отклонить жалобу</button>}
                  {report.status !== 'dismissed' && (report.comment_exists || (report.comment_image_path && !report.comment_image_cleaned_at)) && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMatchCommentReport(report, 'resolved', true)} className="rounded-full border border-rose-400/30 px-3 py-2 text-xs font-semibold text-rose-200 disabled:opacity-40">{saving === report.report_id ? 'Сохранение…' : report.comment_exists ? 'Удалить комментарий и закрыть жалобу' : 'Подтвердить удаление и закрыть жалобу'}</button>}
                  {report.comment_image_cleanup_allowed && <button type="button" disabled={saving === report.report_id} onClick={() => void cleanupMatchCommentReportImage(report)} className="rounded-full border border-amber-400/30 px-3 py-2 text-xs font-semibold text-amber-100 disabled:opacity-40">{saving === report.report_id ? 'Очистка…' : 'Очистить фото из хранилища'}</button>}
                </div>
              </article>
            ))}
          </div>
        </div>
      )}

      {view === 'match_reports' && (
        <div className="mt-5">
          <p className="mb-4 text-sm leading-6 text-white/50">Жалобы на объявления матчей. Очередь доступна только назначенному и проверенному взрослому оператору.</p>
          {matchReportsError && <p role="alert" className="mb-4 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200">{matchReportsError}</p>}
          {matchReportsLoading && <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>}
          {!matchReportsLoading && !matchReportsError && matchReports.length === 0 && <p className="mt-10 text-center text-sm text-white/45">Жалоб на матчи нет.</p>}
          <div className="space-y-4">
            {matchReports.map((report) => (
              <article key={report.report_id} className="rounded-2xl border border-white/10 bg-ink-900/60 p-4 sm:p-5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="rounded-full bg-white/10 px-3 py-1 text-xs text-white/75">{statusLabel(report.status)}</span>
                  <time className="text-xs text-white/40">{new Date(report.created_at).toLocaleString('ru-RU', { timeZone: 'Europe/Moscow' })}</time>
                </div>
                <h3 className="mt-3 text-sm font-bold text-white">{report.match_title}</h3>
                <p className="mt-1 text-xs text-white/50">Организатор: {report.organizer_name} · Жалобу отправил: {report.reporter_nickname}</p>
                <p className="mt-3 text-xs text-amber-200/80">Причина: {matchReportReasonLabel[report.reason]}</p>
                {report.details && <p className="mt-2 whitespace-pre-wrap text-sm text-white/65">{report.details}</p>}
                <p className="mt-2 text-xs text-white/40">Состояние матча: {report.match_status ?? 'Объявление удалено'}</p>
                <label className="mt-4 block text-xs text-white/55">Заметка модератора
                  <textarea rows={2} maxLength={500} value={matchReportNotes[report.report_id] ?? report.moderator_note ?? ''} onChange={(event) => setMatchReportNotes((prev) => ({ ...prev, [report.report_id]: event.target.value }))} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2 text-sm text-white outline-none focus:border-spark-500/60" placeholder="Краткое обоснование решения" />
                </label>
                <div className="mt-4 flex flex-wrap gap-2">
                  {report.status !== 'reviewing' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMatchReport(report, 'reviewing')} className="rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/75 disabled:opacity-40">На проверке</button>}
                  {report.status !== 'resolved' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMatchReport(report, 'resolved')} className="rounded-full border border-emerald-400/30 px-3 py-2 text-xs font-semibold text-emerald-200 disabled:opacity-40">Закрыть жалобу</button>}
                  {report.status !== 'dismissed' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMatchReport(report, 'dismissed')} className="rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/75 disabled:opacity-40">Отклонить</button>}
                  {report.status !== 'dismissed' && report.match_status === 'approved' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMatchReport(report, 'resolved', true)} className="rounded-full border border-rose-400/30 px-3 py-2 text-xs font-semibold text-rose-200 disabled:opacity-40">Снять матч с публикации</button>}
                </div>
              </article>
            ))}
          </div>
        </div>
      )}

      {view === 'message_reports' && (
        <div className="mt-5">
          <p className="mb-4 text-sm leading-6 text-white/50">
            Снимки отдельных личных и групповых сообщений. Эта очередь закрыта, пока не назначен и не подтверждён взрослый оператор безопасности.
          </p>
          {messageReportsError && <p role="alert" className="mb-4 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200">{messageReportsError}</p>}
          {messageReportsLoading && <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>}
          {!messageReportsLoading && !messageReportsError && messageReports.length === 0 && <p className="mt-10 text-center text-sm text-white/45">Жалоб на сообщения нет.</p>}
          <div className="space-y-4">
            {messageReports.map((report) => (
              <article key={report.report_id} className="rounded-2xl border border-white/10 bg-ink-900/60 p-4 sm:p-5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <span className="rounded-full bg-white/10 px-3 py-1 text-xs text-white/75">{statusLabel(report.status)}</span>
                  <time className="text-xs text-white/40">{new Date(report.created_at).toLocaleString('ru-RU')}</time>
                </div>
                <p className="mt-3 text-xs text-white/50">
                  {report.message_type === 'direct' ? 'Личное сообщение' : 'Сообщение сообщества'} · Автор: {report.author_nickname}
                </p>
                <p className="mt-3 whitespace-pre-wrap break-words rounded-xl bg-ink-950/80 p-3 text-sm text-white/80">{report.message_body}</p>
                <p className="mt-3 text-xs text-amber-200/80">Причина: {report.reason}</p>
                {report.details && <p className="mt-2 whitespace-pre-wrap text-sm text-white/60">Пояснение: {report.details}</p>}
                <label className="mt-4 block text-xs text-white/55">Заметка модератора
                  <textarea rows={2} maxLength={500} value={messageReportNotes[report.report_id] ?? report.moderator_note ?? ''} onChange={(event) => setMessageReportNotes((prev) => ({ ...prev, [report.report_id]: event.target.value }))} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2 text-sm text-white outline-none focus:border-spark-500/60" placeholder="Краткое обоснование решения" />
                </label>
                <div className="mt-4 flex flex-wrap gap-2">
                  {report.status !== 'reviewing' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMessageReport(report, 'reviewing')} className="rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/75 disabled:opacity-40">На проверке</button>}
                  {report.status !== 'resolved' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMessageReport(report, 'resolved')} className="rounded-full border border-emerald-400/30 px-3 py-2 text-xs font-semibold text-emerald-200 disabled:opacity-40">Закрыть без удаления</button>}
                  {report.status !== 'dismissed' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMessageReport(report, 'dismissed')} className="rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/75 disabled:opacity-40">Отклонить</button>}
                  {report.status !== 'dismissed' && <button type="button" disabled={saving === report.report_id} onClick={() => void reviewMessageReport(report, 'resolved', true)} className="rounded-full border border-rose-400/30 px-3 py-2 text-xs font-semibold text-rose-200 disabled:opacity-40">Удалить сообщение и закрыть жалобу</button>}
                </div>
              </article>
            ))}
          </div>
        </div>
      )}

      {view === 'history' && (
        <div className="mt-5">
          {historyError && (
            <div role="alert" className="flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 p-3 text-sm text-rose-200">
              <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" /> {historyError}
            </div>
          )}
          {historyNotice && <p className="mb-3 rounded-xl border border-amber-300/20 bg-amber-300/5 p-3 text-xs text-amber-100/75">{historyNotice}</p>}
          {historyLoading && <div className="flex justify-center py-12"><Loader2 className="h-6 w-6 animate-spin text-white/50" /></div>}
          {!historyLoading && !historyError && history.length === 0 && (
            <p className="mt-10 text-center text-sm text-white/45">Записей пока нет.</p>
          )}
          {!historyLoading && !historyError && history.length > 0 && (
            <>
              <p className="mb-3 text-xs text-white/40">Последние {history.length} действий. Доступ ограничен серверной ролью модератора.</p>
              <div className="space-y-2">
                {history.map((entry) => (
                  <article key={entry.id} className="rounded-2xl border border-white/10 bg-ink-900/60 p-4">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <span className="text-sm font-semibold text-white">{entry.action === 'status_change' ? 'Изменение статуса жалобы' : entry.action === 'comment_removed' ? 'Комментарий удалён' : entry.action === 'comment_already_removed' ? 'Комментарий уже был удалён' : entry.action === 'comment_image_cleaned' ? 'Фото очищено из хранилища' : entry.action}</span>
                      <time className="text-xs text-white/40">{new Date(entry.created_at).toLocaleString('ru-RU')}</time>
                    </div>
                    {entry.match_title && <p className="mt-1 text-xs text-white/50">Матч: {entry.match_title}</p>}
                    <div className="mt-2 grid gap-1 text-xs text-white/55 sm:grid-cols-2">
                      <p>Жалоба: <span className="font-mono">{entry.report_id.slice(0, 8)}</span></p>
                      <p>Модератор: <span className="font-mono">{entry.moderator_id?.slice(0, 8) ?? '—'}</span></p>
                    </div>
                    {(entry.previous_status || entry.new_status) && (
                      <p className="mt-2 text-sm text-white/75">
                        {statusLabel(entry.previous_status)} → {statusLabel(entry.new_status)}
                      </p>
                    )}
                    {entry.note && <p className="mt-2 whitespace-pre-wrap text-sm text-white/60">{entry.note}</p>}
                  </article>
                ))}
              </div>
            </>
          )}
        </div>
      )}
      {view === 'account_safety' && <AccountSafetyPanel />}
    </section>
  );
}
