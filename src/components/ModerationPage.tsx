import { useCallback, useEffect, useState } from 'react';
import { AlertCircle, Loader2, ShieldCheck, RefreshCw } from 'lucide-react';
import { supabase } from '@/lib/supabase';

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

const statuses = [
  { value: 'new', label: 'Новая' },
  { value: 'reviewing', label: 'На проверке' },
  { value: 'resolved', label: 'Решена' },
  { value: 'dismissed', label: 'Отклонена' },
] as const;

export default function ModerationPage() {
  const [reports, setReports] = useState<ReportRow[]>([]);
  const [filter, setFilter] = useState('new');
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    const { data, error: rpcError } = await supabase.rpc('list_reports', {
      p_status: filter === 'all' ? null : filter,
    });
    if (rpcError) {
      setError(rpcError.message);
      setReports([]);
    } else {
      setReports((data ?? []) as ReportRow[]);
    }
    setLoading(false);
  }, [filter]);

  useEffect(() => { void load(); }, [load]);

  const updateStatus = async (report: ReportRow, status: string) => {
    setSaving(report.id);
    setError(null);
    const { error: rpcError } = await supabase.rpc('update_report_status', {
      p_report_id: report.id,
      p_new_status: status,
      p_note: notes[report.id]?.trim() || null,
    });
    if (rpcError) {
      setError(rpcError.message);
    } else {
      await load();
    }
    setSaving(null);
  };

  return (
    <section className="mx-auto max-w-5xl px-5 py-8 sm:px-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <div className="flex items-center gap-2">
            <ShieldCheck className="h-6 w-6 text-spark-300" />
            <h1 className="font-display text-2xl font-extrabold tracking-tight">Модерация</h1>
          </div>
          <p className="mt-1 text-sm text-white/50">Очередь жалоб и история решений через серверные RPC.</p>
        </div>
        <button onClick={() => void load()} disabled={loading} className="inline-flex items-center gap-2 rounded-full border border-white/15 px-4 py-2 text-sm text-white/80 disabled:opacity-50">
          <RefreshCw className="h-4 w-4" /> Обновить
        </button>
      </div>

      <div className="mt-6 flex flex-wrap gap-2">
        {[{ value: 'new', label: 'Новые' }, { value: 'reviewing', label: 'На проверке' }, { value: 'resolved', label: 'Решённые' }, { value: 'dismissed', label: 'Отклонённые' }, { value: 'all', label: 'Все' }].map((item) => (
          <button key={item.value} onClick={() => setFilter(item.value)} className={`rounded-full border px-3.5 py-2 text-sm ${filter === item.value ? 'border-spark-400 bg-spark-500/20 text-white' : 'border-white/10 text-white/60'}`}>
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
              <span className="rounded-full bg-white/10 px-3 py-1 text-xs text-white/75">{statuses.find((s) => s.value === report.status)?.label ?? report.status}</span>
              <time className="text-xs text-white/40">{new Date(report.created_at).toLocaleString('ru-RU')}</time>
            </div>
            <p className="mt-3 text-sm text-white/90">{report.reason}</p>
            <div className="mt-2 grid gap-1 text-xs text-white/50 sm:grid-cols-2">
              <p>Отправитель: {report.reporter_nick ?? 'Профиль недоступен'}</p>
              <p>На пользователя: {report.reported_nick ?? 'Профиль недоступен'}</p>
            </div>
            <label className="mt-4 block text-xs text-white/55">
              Заметка модератора
              <textarea value={notes[report.id] ?? report.moderator_note ?? ''} onChange={(e) => setNotes((p) => ({ ...p, [report.id]: e.target.value }))} maxLength={1000} rows={2} className="mt-1.5 w-full rounded-xl border border-white/10 bg-ink-950 px-3 py-2 text-sm text-white outline-none focus:border-spark-500/60" placeholder="Краткое обоснование решения" />
            </label>
            <div className="mt-3 flex flex-wrap gap-2">
              {statuses.filter((s) => s.value !== report.status).map((status) => (
                <button key={status.value} disabled={saving === report.id} onClick={() => void updateStatus(report, status.value)} className="rounded-full border border-white/15 px-3 py-2 text-xs font-semibold text-white/80 hover:bg-white/10 disabled:opacity-40">
                  {saving === report.id ? 'Сохранение…' : status.label}
                </button>
              ))}
            </div>
          </article>
        ))}
      </div>
    </section>
  );
}
