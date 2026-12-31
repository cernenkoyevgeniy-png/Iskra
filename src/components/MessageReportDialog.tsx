import { safeErrorMessage } from '@/lib/safeErrorMessage';
import { useState, type FormEvent } from 'react';
import { useDialogFocus } from '@/lib/dialogFocus';
import { AlertCircle, Flag, Loader2, X } from 'lucide-react';
import { reportChatMessage, type ChatMessageReportReason, type ChatMessageType } from '@/lib/messages';

const reasons: Array<{ value: ChatMessageReportReason; label: string }> = [
  { value: 'harassment', label: 'Оскорбления или травля' },
  { value: 'personal_data', label: 'Личные данные или контакты' },
  { value: 'threat', label: 'Угроза или преследование' },
  { value: 'inappropriate', label: 'Неподходящий контент' },
  { value: 'spam', label: 'Спам' },
  { value: 'other', label: 'Другая причина' },
];

export default function MessageReportDialog({
  messageType,
  messageId,
  onClose,
  onSubmitted,
}: {
  messageType: ChatMessageType;
  messageId: string;
  onClose: () => void;
  onSubmitted: () => void;
}) {
  const [reason, setReason] = useState<ChatMessageReportReason>('harassment');
  const [details, setDetails] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [sending, setSending] = useState(false);

  const dialogRef = useDialogFocus<HTMLFormElement>(() => {
    if (!sending) onClose();
  });

  const handleSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      await reportChatMessage(messageType, messageId, reason, details);
      onSubmitted();
      onClose();
    } catch (cause) {
      setError(safeErrorMessage(cause, 'Не удалось отправить жалобу.'));
    } finally {
      setSending(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-[130] flex items-end justify-center bg-black/70 p-3 backdrop-blur-sm sm:items-center"
      role="presentation"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget && !sending) onClose();
      }}
    >
      <form
        ref={dialogRef}
        tabIndex={-1}
        role="dialog"
        aria-modal="true"
        aria-labelledby="message-report-title"
        aria-describedby="message-report-description"
        onSubmit={handleSubmit}
        className="mobile-dialog w-full max-w-md rounded-3xl border border-white/10 bg-ink-900 p-5 shadow-2xl sm:p-6"
      >
        <div className="flex items-start gap-3">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-amber-400/10 text-amber-300">
            <Flag className="h-5 w-5" />
          </span>
          <div className="min-w-0 flex-1">
            <h2 id="message-report-title" className="font-display text-lg font-bold">Пожаловаться на сообщение</h2>
            <p id="message-report-description" className="mt-1 text-sm leading-5 text-white/55">
              Жалоба попадёт в закрытую очередь. Не добавляй адреса, телефоны или ссылки в пояснение.
            </p>
          </div>
          <button type="button" onClick={onClose} disabled={sending} aria-label="Закрыть" className="rounded-full p-1.5 text-white/55 hover:bg-white/10 disabled:opacity-40">
            <X className="h-5 w-5" />
          </button>
        </div>

        <label className="mt-5 block">
          <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Причина</span>
          <select
            value={reason}
            onChange={(event) => setReason(event.target.value as ChatMessageReportReason)}
            disabled={sending}
            className="w-full rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white outline-none focus:border-spark-500/60 disabled:opacity-60"
          >
            {reasons.map((item) => <option key={item.value} value={item.value}>{item.label}</option>)}
          </select>
        </label>

        <label className="mt-4 block">
          <span className="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-white/55">Пояснение · необязательно</span>
          <textarea
            value={details}
            onChange={(event) => setDetails(event.target.value)}
            maxLength={500}
            rows={3}
            disabled={sending}
            placeholder="Кратко опиши, в чём проблема"
            className="w-full resize-y rounded-xl border border-white/10 bg-ink-950 px-3.5 py-3 text-sm text-white placeholder-white/30 outline-none focus:border-spark-500/60 disabled:opacity-60"
          />
          <span className="mt-1 block text-right text-[11px] text-white/35">{details.length}/500</span>
        </label>

        {error && (
          <p role="alert" className="mt-3 flex items-start gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3 py-2.5 text-sm text-rose-200">
            <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
            <span>{error}</span>
          </p>
        )}

        <div className="mt-5 flex gap-2">
          <button type="button" onClick={onClose} disabled={sending} className="flex-1 rounded-full border border-white/15 py-3 text-sm font-semibold text-white/70 disabled:opacity-40">
            Отмена
          </button>
          <button type="submit" disabled={sending} className="inline-flex flex-1 items-center justify-center gap-2 rounded-full bg-spark-500 py-3 text-sm font-bold text-white disabled:opacity-50">
            {sending ? <Loader2 className="h-4 w-4 animate-spin" /> : <Flag className="h-4 w-4" />}
            Отправить
          </button>
        </div>
      </form>
    </div>
  );
}
