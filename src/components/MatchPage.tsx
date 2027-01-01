import { safeErrorMessage } from '@/lib/safeErrorMessage';
import { useDialogFocus } from '@/lib/dialogFocus';
import { useEffect, useRef, useState } from 'react';
import { useAuth } from '@/lib/authContext';
import { LAUNCH_CITY } from '@/lib/types';
import { getMatchCards, recordSwipe, listMyMatches, type MatchCard, type MyMatch } from '@/lib/match';
import {
  Loader2, AlertCircle, Handshake, X, MessageCircle, Sparkles, UserRound, Users, RotateCcw, MapPin,
} from 'lucide-react';
import SparkMark from './SparkMark';
import Avatar from './Avatar';
import UserProfileModal from './UserProfileModal';

type View = 'cards' | 'matches';

export default function MatchPage({ onOpenChat }: { onOpenChat: (userId: string) => void }) {
  const { profile } = useAuth();
  const [view, setView] = useState<View>('cards');
  const [cards, setCards] = useState<MatchCard[]>([]);
  const [index, setIndex] = useState(0);
  const [loading, setLoading] = useState(true);
  const [acting, setActing] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [toast, setToast] = useState<string | null>(null);
  const [matches, setMatches] = useState<MyMatch[]>([]);
  const [matchesLoading, setMatchesLoading] = useState(false);
  const [matchesError, setMatchesError] = useState<string | null>(null);
  const [matchPartner, setMatchPartner] = useState<MatchCard | null>(null);
  const [profileUserId, setProfileUserId] = useState<string | null>(null);
  const [profileFallback, setProfileFallback] = useState<Partial<{ nickname: string; avatar_url: string | null; bio: string; interests: string[]; city: string | null; school: string | null; grade: string | null }> | undefined>(undefined);

  // Ignore out-of-order results and late completions after this screen unmounts.
  const cardsRequestId = useRef(0);
  const matchesRequestId = useRef(0);
  const swipeRequestId = useRef(0);
  const actingRef = useRef(false);

  const loadCards = async () => {
    // Do not replace the card deck while a swipe is being committed.
    if (actingRef.current) return;
    const requestId = ++cardsRequestId.current;
    setLoading(true);
    setErr(null);
    try {
      const list = await getMatchCards(20, profile?.city?.trim() || LAUNCH_CITY);
      if (requestId !== cardsRequestId.current) return;
      setCards(list);
      setIndex(0);
    } catch (e) {
      if (requestId === cardsRequestId.current) {
        setErr(safeErrorMessage(e, 'Не удалось загрузить список партнёров.'));
      }
    } finally {
      if (requestId === cardsRequestId.current) setLoading(false);
    }
  };

  const loadMatches = async () => {
    const requestId = ++matchesRequestId.current;
    setMatchesLoading(true);
    setMatchesError(null);
    try {
      const list = await listMyMatches();
      if (requestId === matchesRequestId.current) setMatches(list);
    } catch (error) {
      if (requestId === matchesRequestId.current) {
        setMatchesError(safeErrorMessage(error, 'Не удалось загрузить список партнёров'));
      }
    } finally {
      if (requestId === matchesRequestId.current) setMatchesLoading(false);
    }
  };

  useEffect(() => {
    if (view === 'cards' && cards.length === 0) void loadCards();
    if (view === 'matches') void loadMatches();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [view]);

  useEffect(() => () => {
    cardsRequestId.current += 1;
    matchesRequestId.current += 1;
    swipeRequestId.current += 1;
    actingRef.current = false;
  }, []);

  const handleAction = async (action: 'like' | 'skip') => {
    const card = cards[index];
    // A ref closes the double-click window before React has rendered disabled state.
    if (!card || actingRef.current) return;
    const actionId = ++swipeRequestId.current;
    actingRef.current = true;
    setActing(true);
    setErr(null);
    try {
      const res = await recordSwipe(card.id, action);
      if (actionId !== swipeRequestId.current) return;
      if (action === 'like' && res.matched) {
        setMatchPartner(card);
        setToast('Вы выбрали друг друга как спортивных партнёров. Можно связаться.');
        await loadMatches();
      }
      if (actionId !== swipeRequestId.current) return;
      setIndex((i) => i + 1);
    } catch (e) {
      if (actionId === swipeRequestId.current) {
        setErr(safeErrorMessage(e, 'Не удалось сохранить выбор партнёра.'));
      }
    } finally {
      if (actionId === swipeRequestId.current) {
        actingRef.current = false;
        setActing(false);
      }
    }
  };

  const current = cards[index];
  const empty = !loading && index >= cards.length && cards.length > 0;

  return (
    <div className="iskra-page mx-auto max-w-2xl px-5 py-8 sm:px-6">
      <div className="flex items-center gap-2">
        <SparkMark className="h-7 w-7" animate />
        <h1 className="font-display text-2xl font-extrabold tracking-tight">Спортивные партнёры</h1>
      </div>
      <p className="mt-1 text-sm text-white/55">Находи людей для тренировок, матчей и общих спортивных целей</p>

      {/* Вкладки */}
      <div className="mt-5 inline-flex rounded-full border border-white/10 bg-ink-900/60 p-1">
        <button
          onClick={() => setView('cards')}
          className={`inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-sm font-semibold transition-all ${
            view === 'cards' ? 'bg-spark-500 text-white' : 'text-white/60 hover:text-white'
          }`}
        >
          <Sparkles className="h-4 w-4" /> Карточки
        </button>
        <button
          onClick={() => setView('matches')}
          className={`inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-sm font-semibold transition-all ${
            view === 'matches' ? 'bg-spark-500 text-white' : 'text-white/60 hover:text-white'
          }`}
        >
          <Handshake className="h-4 w-4" /> Взаимный интерес
          {matches.length > 0 && (
            <span className="ml-0.5 rounded-full bg-spark-500/30 px-1.5 text-[11px] font-bold">{matches.length}</span>
          )}
        </button>
      </div>

      {err && (
        <div className="mt-4 flex items-center gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
          <AlertCircle className="h-4 w-4 shrink-0" /> {err}
        </div>
      )}

      {toast && (
        <div className="mt-4 flex items-center gap-2 rounded-xl border border-emerald-400/30 bg-emerald-400/10 px-3.5 py-2.5 text-sm text-emerald-200">
          <Handshake className="h-4 w-4 shrink-0" /> {toast}
        </div>
      )}

      {view === 'cards' && (
        <CardsView
          loading={loading}
          current={current}
          error={err}
          empty={!!empty}
          hasInterests={(profile?.interests.length ?? 0) > 0}
          acting={acting}
          onLike={() => handleAction('like')}
          onSkip={() => handleAction('skip')}
          onReset={loadCards}
          onOpenProfile={(card) => {
            setProfileUserId(card.id);
            setProfileFallback({
              nickname: card.nickname,
              avatar_url: card.avatar_url,
              bio: card.bio,
              interests: card.interests,
              city: card.city,
            });
          }}
        />
      )}

      {view === 'matches' && (
        <MatchesView
          loading={matchesLoading}
          matches={matches}
          error={matchesError}
          onRetry={() => void loadMatches()}
          onOpenChat={onOpenChat}
          onOpenProfile={(m) => {
            setProfileUserId(m.id);
            setProfileFallback({
              nickname: m.nickname,
              avatar_url: m.avatar_url,
              bio: m.bio,
              interests: m.interests,
            });
          }}
        />
      )}

      {matchPartner && (
        <MatchToast
          card={matchPartner}
          onChat={() => {
            onOpenChat(matchPartner.id);
            setMatchPartner(null);
            setToast(null);
          }}
          onClose={() => {
            setMatchPartner(null);
            setToast(null);
          }}
        />
      )}

      {profileUserId && (
        <UserProfileModal
          key={profileUserId}
          userId={profileUserId}
          fallback={profileFallback}
          showLike
          onClose={() => { setProfileUserId(null); setProfileFallback(undefined); }}
          onOpenChat={onOpenChat}
          onLiked={(matched) => {
            if (matched) {
              setToast('Взаимное совпадение! Можно начать переписку.');
              loadMatches();
            }
          }}
        />
      )}
    </div>
  );
}

function AvatarLarge({ url, name }: { url: string | null; name: string }) {
  return <Avatar url={url} name={name} size="xl" className="!h-32 !w-32 !text-3xl" />;
}

function CardsView({
  loading, current, error, empty, hasInterests, acting, onLike, onSkip, onReset, onOpenProfile,
}: {
  loading: boolean;
  current: MatchCard | undefined;
  error: string | null;
  empty: boolean;
  hasInterests: boolean;
  acting: boolean;
  onLike: () => void;
  onSkip: () => void;
  onReset: () => void;
  onOpenProfile: (card: MatchCard) => void;
}) {
  if (loading) {
    return (
      <div className="mt-10 flex justify-center">
        <Loader2 className="h-7 w-7 animate-spin text-white/40" />
      </div>
    );
  }

  if (!current && error) {
    return (
      <div role="alert" className="mt-8 rounded-3xl border border-rose-500/25 bg-rose-500/[0.05] p-8 text-center">
        <AlertCircle className="mx-auto h-9 w-9 text-rose-300" />
        <p className="mt-3 font-display text-lg font-bold">Не удалось загрузить карточки</p>
        <p className="mt-2 text-sm text-white/55">Проверь подключение и повтори попытку.</p>
        <button
          type="button"
          onClick={onReset}
          className="mt-5 inline-flex items-center gap-2 rounded-full bg-spark-500 px-5 py-2.5 text-sm font-semibold text-white"
        >
          <RotateCcw className="h-4 w-4" /> Повторить
        </button>
      </div>
    );
  }

  if (empty || !current) {
    return (
      <div className="mt-8 rounded-3xl border border-white/10 bg-ink-900/50 p-10 text-center">
        <Users className="mx-auto h-10 w-10 text-white/25" />
        <p className="mt-3 font-display text-lg font-bold">Карточки закончились</p>
        <p className="mt-1 text-sm text-white/55">
          {hasInterests
            ? 'Ты посмотрел все доступные карточки. Загрузи ещё или зайди позже — могут появиться новые люди.'
            : 'Выбери виды спорта и интересы в профиле — тогда здесь появятся подходящие партнёры.'}
        </p>
        <button
          onClick={onReset}
          className="mt-5 inline-flex items-center gap-2 rounded-full bg-spark-500 px-5 py-2.5 text-sm font-semibold text-white transition-transform hover:scale-105"
        >
          <RotateCcw className="h-4 w-4" /> Загрузить ещё
        </button>
      </div>
    );
  }

  const pct = Math.min(100, Math.max(0, Math.round(current.match_percent ?? 0)));

  return (
    <div className="mt-6">
      <div className="relative mx-auto max-w-3xl overflow-hidden rounded-[2rem] border border-white/10 bg-[#17191e] shadow-2xl">
        <div className="pointer-events-none absolute inset-x-0 top-0 h-40 bg-gradient-to-br from-spark-500/15 via-transparent to-transparent" />
        <div className="relative grid gap-6 p-5 sm:p-7 md:grid-cols-[minmax(0,1fr)_13rem]">
          <div className="min-w-0">
            <div className="mb-5 inline-flex items-center gap-2 rounded-full border border-spark-500/25 bg-spark-500/10 px-3 py-1.5 text-[10px] font-extrabold tracking-[.15em] text-spark-200">
              <Sparkles className="h-3.5 w-3.5" /> ПОДХОДИТ ПО ИНТЕРЕСАМ
            </div>
            <div className="flex items-center gap-4">
              <button type="button" onClick={() => onOpenProfile(current)} aria-label={`Открыть профиль ${current.nickname}`} className="shrink-0 transition-transform hover:scale-105">
                <AvatarLarge url={current.avatar_url} name={current.nickname} />
              </button>
              <div className="min-w-0">
                <button
                  onClick={() => onOpenProfile(current)}
                  className="max-w-full truncate text-left font-display text-2xl font-extrabold tracking-tight text-white transition-colors hover:text-spark-300"
                >
                  {current.nickname}
                </button>
                <p className="mt-1 flex items-center gap-1 text-xs text-white/45"><MapPin className="h-3 w-3" />{current.city || LAUNCH_CITY}</p>
                <button
                  onClick={() => onOpenProfile(current)}
                  className="mt-2 inline-flex items-center gap-1 text-xs font-semibold text-spark-300 transition-colors hover:text-spark-200"
                >
                  <UserRound className="h-3 w-3" /> Смотреть профиль
                </button>
              </div>
            </div>
            {current.bio && <p className="mt-5 max-w-xl text-sm leading-6 text-white/65">{current.bio}</p>}
            {current.interests.length > 0 && (
              <div className="mt-5">
                <p className="mb-2 text-[10px] font-bold uppercase tracking-[.15em] text-white/40">Спортивные интересы</p>
                <div className="flex flex-wrap gap-1.5">
                  {current.interests.slice(0, 8).map((i) => {
                    const shared = current.recommended_reason.includes(i);
                    return (
                      <span
                        key={i}
                        className={`rounded-full border px-3 py-1.5 text-[11px] font-semibold ${
                          shared ? 'border-spark-500/30 bg-spark-500/15 text-spark-200' : 'border-white/10 bg-white/[0.05] text-white/65'
                        }`}
                      >
                        {i}
                      </span>
                    );
                  })}
                </div>
              </div>
            )}
          </div>

          <aside className="flex flex-col justify-center rounded-2xl border border-white/10 bg-ink-950/70 p-4">
            <p className="text-[10px] font-extrabold uppercase tracking-[.16em] text-white/40">Ваше совпадение</p>
            <p className="mt-2 font-display text-5xl font-black tracking-tight text-spark-400">{pct}<span className="text-2xl">%</span></p>
            <div className="mt-3 h-2 overflow-hidden rounded-full bg-white/10">
              <div className="h-full rounded-full bg-spark-500 transition-all" style={{ width: `${pct}%` }} />
            </div>
            <div className="mt-4 flex items-center gap-2">
              <Handshake className="h-4 w-4 text-spark-300" />
              <span className="text-sm font-bold text-white">{current.common_interests} общих интереса</span>
            </div>
            <p className="mt-2 text-xs leading-5 text-white/40">Процент рассчитан по совпадению выбранных интересов.</p>
          </aside>
        </div>
      </div>

      {/* Кнопки */}
      <div className="mx-auto mt-6 flex max-w-3xl items-center justify-center gap-4">
        <button
          onClick={onSkip}
          disabled={acting}
          className="flex h-14 w-14 items-center justify-center rounded-full border border-white/15 bg-ink-900 text-white/80 shadow-lg transition-all hover:scale-110 disabled:opacity-50"
          title="Пропустить"
          aria-label="Пропустить спортсмена"
        >
          <X className="h-6 w-6" />
        </button>
        <button
          onClick={onLike}
          disabled={acting}
          className="flex h-16 w-16 items-center justify-center rounded-full bg-spark-500 text-white shadow-xl transition-all hover:scale-110 disabled:opacity-50"
          title="Хочу тренироваться вместе"
          aria-label="Выбрать спортивного партнёра"
        >
          {acting ? <Loader2 className="h-6 w-6 animate-spin" /> : <Handshake className="h-7 w-7" />}
        </button>
      </div>
      <p className="mt-3 text-center text-xs text-white/40">
        <Handshake className="mr-1 inline h-3 w-3 text-spark-300" /> Хочу тренироваться вместе
        <span className="mx-2">·</span>
        <X className="mr-1 inline h-3 w-3" /> Пропустить
      </p>
    </div>
  );
}

function MatchesView({
  loading, matches, error, onRetry, onOpenChat, onOpenProfile,
}: {
  loading: boolean;
  matches: MyMatch[];
  error: string | null;
  onRetry: () => void;
  onOpenChat: (id: string) => void;
  onOpenProfile: (m: MyMatch) => void;
}) {
  if (loading) {
    return (
      <div className="mt-10 flex justify-center">
        <Loader2 className="h-6 w-6 animate-spin text-white/40" />
      </div>
    );
  }

  return (
    <div className="mt-6">
      {error && (
        <div role="alert" className="flex items-center justify-between gap-3 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3.5 py-2.5 text-sm text-rose-200">
          <span>{error}</span>
          <button onClick={onRetry} className="shrink-0 rounded-full border border-rose-300/30 px-3 py-1 text-xs font-semibold">Повторить</button>
        </div>
      )}
      {!error && matches.length === 0 && (
        <div className="mt-8 rounded-3xl border border-white/10 bg-ink-900/50 p-10 text-center">
          <Handshake className="mx-auto h-10 w-10 text-white/25" />
          <p className="mt-3 font-display text-lg font-bold">Пока нет взаимных партнёров</p>
          <p className="mt-1 text-sm text-white/55">
            Отмечай «Хочу тренироваться вместе». Когда интерес будет взаимным, вы сможете начать общение.
          </p>
        </div>
      )}
      {!error && matches.length > 0 && (
        <div className="grid gap-3 sm:grid-cols-2">
      {matches.map((m) => (
        <div key={m.match_id} className="card-hover rounded-2xl border border-white/10 bg-ink-900/50 p-4">
          <div className="flex items-center gap-3">
            <button type="button" onClick={() => onOpenProfile(m)} aria-label={`Открыть профиль ${m.nickname}`}>
              <Avatar url={m.avatar_url} name={m.nickname} size="lg" />
            </button>
            <button onClick={() => onOpenProfile(m)} className="min-w-0 flex-1 text-left">
              <p className="truncate font-display text-base font-bold">{m.nickname}</p>
              <p className="text-[11px] text-white/45">
                Вы нашли общие спортивные интересы · {new Date(m.matched_at).toLocaleDateString('ru-RU')}
              </p>
            </button>
            {m.common_interests > 0 && (
              <span className="rounded-full bg-spark-500/20 px-2.5 py-1 text-[11px] font-semibold text-spark-200">
                {m.common_interests} общих
              </span>
            )}
          </div>
          {m.bio && <p className="mt-2 truncate text-xs text-white/55">{m.bio}</p>}
          {m.interests.length > 0 && (
            <div className="mt-2 flex flex-wrap gap-1.5">
              {m.interests.slice(0, 5).map((i) => (
                <span key={i} className="rounded-full bg-white/10 px-2 py-0.5 text-[11px] text-white/70">#{i}</span>
              ))}
            </div>
          )}
          <div className="mt-3 flex gap-2">
            <button
              onClick={() => onOpenChat(m.id)}
              className="inline-flex flex-1 items-center justify-center gap-2 rounded-full bg-spark-500 px-4 py-2.5 text-sm font-semibold text-white transition-transform hover:scale-[1.02]"
            >
              <MessageCircle className="h-4 w-4" /> Написать
            </button>
            <button
              onClick={() => onOpenProfile(m)}
              className="inline-flex items-center justify-center gap-1.5 rounded-full border border-white/15 px-4 py-2.5 text-sm font-semibold text-white/80 transition-colors hover:bg-white/5"
            >
              Профиль
            </button>
          </div>
        </div>
      ))}
        </div>
      )}
    </div>
  );
}

function MatchToast({ card, onChat, onClose }: { card: MatchCard; onChat: () => void; onClose: () => void }) {
  const dialogRef = useDialogFocus<HTMLDivElement>(onClose);
  return (
    <div className="fixed inset-0 z-[70] flex items-center justify-center bg-black/70 p-4 backdrop-blur-sm"
      role="presentation" onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}>
      <div ref={dialogRef} role="dialog" aria-modal="true" aria-labelledby="match-toast-title" tabIndex={-1}
        className="w-full max-w-sm rounded-3xl border border-spark-500/30 bg-ink-900 p-6 text-center shadow-2xl"
        onClick={(e) => e.stopPropagation()}>
        <div className="mx-auto flex h-16 w-16 items-center justify-center rounded-full bg-spark-500">
          <Handshake className="h-8 w-8 text-white" />
        </div>
        <h2 id="match-toast-title" className="mt-4 font-display text-xl font-extrabold">Есть взаимный интерес!</h2>
        <p className="mt-1 text-sm text-white/65">
          Вы с <span className="font-semibold text-spark-300">{card.nickname}</span> хотите заниматься спортом вместе.
        </p>
        <div className="mt-5 flex gap-2">
          <button onClick={onClose} className="flex-1 rounded-full border border-white/15 py-2.5 text-sm text-white/70">
            Позже
          </button>
          <button
            onClick={onChat}
            className="flex-1 inline-flex items-center justify-center gap-1.5 rounded-full bg-spark-500 py-2.5 text-sm font-semibold text-white"
          >
            <MessageCircle className="h-4 w-4" /> Написать
          </button>
        </div>
      </div>
    </div>
  );
}
