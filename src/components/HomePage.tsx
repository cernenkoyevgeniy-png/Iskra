import { useEffect, useState, type ReactNode } from 'react';
import {
  ArrowRight, ArrowUpRight, CalendarDays, CheckCircle2, ChevronRight,
  Handshake, MapPin, MessageCircle, Search, ShieldCheck,
  RefreshCw, Users, Zap,
} from 'lucide-react';
import { useAuth } from '@/lib/authContext';
import { LAUNCH_CITY, SPORT_CATEGORIES } from '@/lib/types';
import type { Group } from '@/lib/types';
import { listRecommended, type RecommendedUser } from '@/lib/profiles';
import { listMyGroups } from '@/lib/groups';
import Avatar from '@/components/Avatar';
import type { Tab } from '@/components/AppNav';

type Props = {
  onNavigate: (tab: Tab) => void;
  onOpenChat: (userId: string) => void;
  onSelectSport: (sportKey: string) => void;
};

const sports = [
  { name: 'Волейбол', key: 'volleyball', image: '/visuals/volleyball.svg', note: 'Собери состав' },
  { name: 'Баскетбол', key: 'basketball', image: '/visuals/basketball.svg', note: 'Найди игроков' },
  { name: 'Футбол', key: 'football', image: '/visuals/football.svg', note: 'Играй вместе' },
  { name: 'Тренажёрный зал', key: 'gym', image: '/visuals/gym.svg', note: 'Тренируйся с кем-то' },
];

function sportLabel(key: string) {
  return SPORT_CATEGORIES.find((sport) => sport.key === key)?.label ?? 'Спорт';
}

export default function HomePage({ onNavigate, onOpenChat, onSelectSport }: Props) {
  const { profile } = useAuth();
  const nickname = profile?.nickname?.trim() || 'спортсмен';
  const city = profile?.city?.trim() || LAUNCH_CITY;
  const visible = !profile?.hidden_from_search;
  const [recommendations, setRecommendations] = useState<RecommendedUser[]>([]);
  const [recommendationsLoading, setRecommendationsLoading] = useState(true);
  const [recommendationsError, setRecommendationsError] = useState<string | null>(null);
  const [communities, setCommunities] = useState<(Group & { member_count: number })[]>([]);
  const [communitiesLoading, setCommunitiesLoading] = useState(true);
  const [communitiesError, setCommunitiesError] = useState(false);
  const [reloadKey, setReloadKey] = useState(0);

  useEffect(() => {
    let active = true;
    setRecommendationsLoading(true);
    setCommunitiesLoading(true);
    setRecommendationsError(null);
    setCommunitiesError(false);

    void Promise.allSettled([
      listRecommended(4, city),
      listMyGroups(),
    ]).then(([recommendationsResult, communitiesResult]) => {
      if (!active) return;

      if (recommendationsResult.status === 'fulfilled') {
        setRecommendations(recommendationsResult.value.filter((person) => person.id !== profile?.id));
        setRecommendationsError(null);
      } else {
        setRecommendations([]);
        setRecommendationsError('Рекомендации пока недоступны.');
      }
      setRecommendationsLoading(false);

      if (communitiesResult.status === 'fulfilled') {
        setCommunities(communitiesResult.value.slice(0, 3));
        setCommunitiesError(false);
      } else {
        setCommunities([]);
        setCommunitiesError(true);
      }
      setCommunitiesLoading(false);
    });

    return () => { active = false; };
  }, [city, profile?.id, reloadKey]);

  return (
    <div className="iskra-home mx-auto max-w-6xl px-4 pb-12 pt-5 sm:px-6 sm:pt-8">
      <header className="mb-6 flex items-center justify-between gap-3">
        <div className="flex items-center gap-2.5">
          <span className="flex h-10 w-10 items-center justify-center rounded-2xl bg-spark-500 text-lg font-black text-white shadow-lg shadow-orange-950/30">И</span>
          <div>
            <p className="text-sm font-extrabold tracking-[0.16em] text-white">ISKRA <span className="text-spark-500">SPORT</span></p>
            <p className="text-[11px] text-white/40">Спортивное сообщество</p>
          </div>
        </div>
        <div className="flex items-center gap-2">
          <span className="hidden items-center gap-1.5 rounded-full border border-white/10 bg-white/[0.04] px-3 py-2 text-xs font-semibold text-white/65 sm:inline-flex">
            <MapPin className="h-3.5 w-3.5 text-spark-400" /> {city}
          </span>
          <button type="button" onClick={() => onNavigate('profile')} aria-label="Открыть профиль" className="flex items-center gap-2 rounded-full border border-white/10 bg-white/[0.04] py-1.5 pl-1.5 pr-3 text-left transition hover:bg-white/[0.08]">
            <Avatar url={profile?.avatar_url ?? null} name={nickname} size="sm" />
            <span className="max-w-28 truncate text-xs font-semibold text-white/80">{nickname}</span>
          </button>
        </div>
      </header>

      <section className="iskra-home-hero relative isolate overflow-hidden rounded-[1.75rem] border border-white/10 bg-[#191a1e]">
        <img src="/visuals/sport-court-hero.svg" alt="" className="absolute inset-0 -z-20 h-full w-full object-cover object-center opacity-30" />
        <div className="absolute inset-0 -z-10 bg-gradient-to-r from-[#101114]/95 via-[#101114]/85 to-[#101114]/45" />
        <div className="grid min-h-[230px] items-center gap-6 px-5 py-6 sm:px-8 sm:py-7 lg:grid-cols-[minmax(0,1fr)_18rem]">
          <div className="max-w-2xl">
            <div className="inline-flex items-center gap-2 rounded-full border border-spark-500/30 bg-black/35 px-3 py-1.5 text-[10px] font-extrabold uppercase tracking-[.14em] text-orange-200">
              <Zap className="h-3.5 w-3.5" /> {city}
            </div>
            <p className="mt-4 text-sm font-semibold text-white/65">Привет, {nickname}!</p>
            <h1 className="mt-1 max-w-2xl text-3xl font-black leading-[1.05] tracking-tight text-white sm:text-4xl">
              Сегодня отличный день, <span className="text-spark-500">чтобы играть.</span>
            </h1>
            <p className="mt-3 max-w-xl text-sm leading-6 text-white/65">
              Находи игроков, собирай команду и тренируйся вместе с теми, кто разделяет твои интересы.
            </p>
          </div>
          <aside className="hidden lg:block">
            <div className="rounded-2xl border border-white/15 bg-black/35 p-4 shadow-xl backdrop-blur-md">
              <div className="flex items-center gap-2">
                <span className="flex h-9 w-9 items-center justify-center rounded-full bg-spark-500/15 text-spark-300"><CheckCircle2 className="h-5 w-5" /></span>
                <span className="text-xs font-bold uppercase tracking-wider text-white/55">Твой профиль</span>
              </div>
              <p className="mt-3 text-base font-extrabold text-white">{visible ? 'Виден спортсменам' : 'Скрыт из поиска'}</p>
              <p className="mt-1 text-xs leading-5 text-white/50">{visible ? 'Другие участники могут найти тебя по спортивным интересам.' : 'Включи видимость, чтобы появляться в рекомендациях.'}</p>
              <button type="button" onClick={() => onNavigate('profile')} className="mt-3 inline-flex items-center gap-1.5 text-xs font-bold text-spark-300 hover:text-white">
                Настройки профиля <ArrowUpRight className="h-3.5 w-3.5" />
              </button>
            </div>
          </aside>
        </div>
      </section>

      <section className="mt-5 grid grid-cols-4 gap-2 sm:gap-4">
        <QuickAction icon={<Search className="h-5 w-5" />} eyebrow="ПОИСК" title="Игроки" description="Найди людей по видам спорта и интересам." onClick={() => onNavigate('people')} />
        <QuickAction icon={<Handshake className="h-5 w-5" />} eyebrow="ПОДБОР" title="Партнёр" description="Посмотри взаимные рекомендации." onClick={() => onNavigate('match')} />
        <QuickAction icon={<Users className="h-5 w-5" />} eyebrow="КОМАНДЫ" title="Команды" description="Общайся и тренируйся вместе." onClick={() => onNavigate('communities')} />
        <QuickAction icon={<CalendarDays className="h-5 w-5" />} eyebrow="ИГРА" title="Матчи" description="Создай матч или найди команду." onClick={() => onNavigate('matches')} />
      </section>

      <section className="mt-10">
        <SectionHeading eyebrow="ВЫБИРАЙ НАПРАВЛЕНИЕ" title="Во что играем?" action="Все спортсмены" onAction={() => onNavigate('people')} />
        <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
          {sports.map((sport) => (
            <button key={sport.key} type="button" onClick={() => onSelectSport(sport.key)} className="group relative isolate aspect-[5/4] overflow-hidden rounded-2xl border border-white/10 bg-white/5 text-left sm:aspect-[4/3]">
              <img src={sport.image} alt="" loading="lazy" className="absolute inset-0 -z-20 h-full w-full object-cover transition duration-500 group-hover:scale-105" />
              <div className="absolute inset-0 -z-10 bg-gradient-to-t from-black/90 via-black/10 to-transparent" />
              <span className="absolute inset-x-3 bottom-3 sm:inset-x-4 sm:bottom-4">
                <span className="block text-base font-extrabold text-white sm:text-lg">{sport.name}</span>
                <span className="mt-0.5 block text-[11px] font-medium text-white/60">{sport.note}</span>
              </span>
              <span className="absolute right-3 top-3 flex h-8 w-8 items-center justify-center rounded-full border border-white/20 bg-black/25 text-white/85 opacity-0 backdrop-blur transition group-hover:opacity-100">
                <ArrowUpRight className="h-4 w-4" />
              </span>
            </button>
          ))}
        </div>
      </section>

      <section className="mt-10">
        <SectionHeading eyebrow="ПОДХОДЯТ ТЕБЕ" title="Спортсмены для знакомства" action="Все рекомендации" onAction={() => onNavigate('people')} />
        {recommendationsLoading ? (
          <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-4">
            {[0, 1, 2, 3].map((item) => <div key={item} className="h-44 animate-pulse rounded-2xl border border-white/10 bg-white/[0.035]" />)}
          </div>
        ) : recommendations.length > 0 ? (
          <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-4">
            {recommendations.map((person) => (
              <article key={person.id} className="rounded-2xl border border-white/10 bg-[#17191e] p-4 transition hover:border-spark-500/35 hover:bg-[#1b1e24]">
                <div className="flex items-center gap-3">
                  <Avatar url={person.avatar_url} name={person.nickname} size="lg" />
                  <div className="min-w-0 flex-1">
                    <p className="truncate font-bold text-white">{person.nickname}</p>
                    <p className="mt-0.5 flex items-center gap-1 text-[11px] text-white/45"><MapPin className="h-3 w-3" />{person.city || city}</p>
                  </div>
                  {person.common_interests > 0 && <span className="shrink-0 rounded-full bg-spark-500/15 px-2 py-1 text-[10px] font-bold text-spark-200">{person.common_interests} общ.</span>}
                </div>
                {person.bio && <p className="mt-3 line-clamp-2 min-h-9 text-xs leading-5 text-white/55">{person.bio}</p>}
                <div className="mt-3 flex min-h-6 flex-wrap gap-1.5">
                  {person.interests.slice(0, 3).map((interest) => (
                    <span key={interest} className="rounded-full bg-white/[0.07] px-2 py-1 text-[10px] text-white/65">{sportLabel(interest)}</span>
                  ))}
                </div>
                <button type="button" onClick={() => onOpenChat(person.id)} className="mt-4 inline-flex w-full items-center justify-center gap-2 rounded-full border border-spark-500/35 bg-spark-500/10 px-3 py-2.5 text-xs font-bold text-spark-200 transition hover:bg-spark-500 hover:text-white">
                  <MessageCircle className="h-3.5 w-3.5" /> Написать
                </button>
              </article>
            ))}
          </div>
        ) : (
          <div className="rounded-2xl border border-white/10 bg-white/[0.025] p-5 sm:p-6">
            <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
              <div>
                <p className="font-bold text-white">{recommendationsError ? 'Рекомендации пока недоступны' : 'Пока нет подходящих профилей'}</p>
                <p className="mt-1 text-sm text-white/50">{recommendationsError || 'Добавь любимые виды спорта в профиль — так будет проще найти единомышленников.'}</p>
              </div>
              <div className="flex shrink-0 flex-wrap gap-2">
                {recommendationsError && (
                  <button type="button" onClick={() => setReloadKey((value) => value + 1)} className="inline-flex items-center justify-center gap-2 rounded-full border border-white/15 px-4 py-2.5 text-xs font-bold text-white/80 hover:bg-white/10">
                    <RefreshCw className="h-3.5 w-3.5" /> Повторить
                  </button>
                )}
                <button type="button" onClick={() => onNavigate('profile')} className="inline-flex shrink-0 items-center justify-center gap-2 rounded-full bg-white/10 px-4 py-2.5 text-xs font-bold text-white hover:bg-white/15">Настроить профиль <ChevronRight className="h-4 w-4" /></button>
              </div>
            </div>
          </div>
        )}
      </section>

      <section className="mt-10 grid gap-5 lg:grid-cols-[1.15fr_.85fr]">
        <div>
          <SectionHeading eyebrow="ТВОЯ КОМАНДА" title="Мои сообщества" action="Открыть все" onAction={() => onNavigate('communities')} />
          {communitiesLoading ? (
            <div className="h-28 animate-pulse rounded-2xl border border-white/10 bg-white/[0.035]" />
          ) : communities.length > 0 ? (
            <div className="space-y-2">
              {communities.map((group) => (
                <button key={group.id} type="button" onClick={() => onNavigate('communities')} className="flex w-full items-center gap-3 rounded-2xl border border-white/10 bg-[#17191e] p-3.5 text-left transition hover:border-spark-500/30">
                  <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-spark-500/15 text-spark-300"><Users className="h-5 w-5" /></span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-bold text-white">{group.name}</span>
                    <span className="mt-0.5 block truncate text-xs text-white/45">{group.sport_key ? sportLabel(group.sport_key) : 'Спортивное сообщество'} · {group.member_count} участников</span>
                  </span>
                  <ChevronRight className="h-4 w-4 shrink-0 text-white/35" />
                </button>
              ))}
            </div>
          ) : communitiesError ? (
            <div className="rounded-2xl border border-dashed border-rose-400/20 p-5">
              <p className="text-sm font-bold text-white">Не удалось загрузить сообщества</p>
              <p className="mt-1 text-xs leading-5 text-white/45">Проверь подключение и повтори запрос. Список не был заменён пустым состоянием.</p>
              <button type="button" onClick={() => setReloadKey((value) => value + 1)} className="mt-3 inline-flex items-center gap-1.5 text-xs font-bold text-spark-300"><RefreshCw className="h-3.5 w-3.5" /> Повторить</button>
            </div>
          ) : (
            <div className="rounded-2xl border border-dashed border-white/15 p-5">
              <p className="text-sm font-bold text-white">Ты пока не состоишь в сообществах</p>
              <p className="mt-1 text-xs leading-5 text-white/45">Найди команду по своему виду спорта или создай собственное сообщество.</p>
              <button type="button" onClick={() => onNavigate('communities')} className="mt-3 inline-flex items-center gap-1.5 text-xs font-bold text-spark-300">Найти сообщество <ArrowRight className="h-3.5 w-3.5" /></button>
            </div>
          )}
        </div>

        <div>
          <SectionHeading eyebrow="ПРОСТО НАЧАТЬ" title="Три шага в ISKRA" />
          <div className="space-y-2">
            <Step number="01" title="Заполни спортивный профиль" description="Укажи виды спорта и интересы." onClick={() => onNavigate('profile')} />
            <Step number="02" title="Найди партнёров" description="Сравни общие интересы и познакомься." onClick={() => onNavigate('match')} />
            <Step number="03" title="Присоединись к команде" description="Общайся в сообществах и следи за событиями." onClick={() => onNavigate('communities')} />
          </div>
        </div>
      </section>

      <div className="mt-10 flex flex-col gap-3 rounded-2xl border border-white/10 bg-white/[0.025] px-4 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-5">
        <div className="flex items-start gap-3">
          <ShieldCheck className="mt-0.5 h-5 w-5 shrink-0 text-spark-400" />
          <div>
            <p className="text-sm font-bold text-white">Безопасность — часть игры</p>
            <p className="mt-1 max-w-2xl text-xs leading-5 text-white/45">Личные контакты и точные адреса не публикуются. Открытые спортивные встречи проходят только после проверки площадки и ответственного взрослого.</p>
          </div>
        </div>
        <button type="button" onClick={() => onNavigate('events')} className="inline-flex shrink-0 items-center justify-center gap-2 rounded-full border border-white/15 px-4 py-2.5 text-xs font-bold text-white/75 transition hover:border-spark-500/40 hover:text-white">
          События <ArrowUpRight className="h-3.5 w-3.5" />
        </button>
      </div>
    </div>
  );
}

function QuickAction({
  icon, eyebrow, title, description, onClick,
}: {
  icon: ReactNode;
  eyebrow: string;
  title: string;
  description: string;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={`${title}. ${description}`}
      className="group flex min-w-0 flex-col items-center justify-center gap-2 rounded-2xl border border-white/10 bg-[#17191e] px-1.5 py-3 text-center transition hover:-translate-y-0.5 hover:border-spark-500/35 hover:bg-[#1c1f25] sm:gap-2.5 sm:px-3 sm:py-4"
    >
      <span className="flex h-12 w-12 items-center justify-center rounded-full border border-spark-500/20 bg-spark-500/12 text-spark-300 shadow-[0_6px_24px_rgba(255,106,0,.08)] transition group-hover:border-spark-500/40 group-hover:bg-spark-500 group-hover:text-white sm:h-14 sm:w-14">
        {icon}
      </span>
      <span className="min-w-0">
        <span className="hidden text-[9px] font-extrabold tracking-[.14em] text-spark-400 sm:block">{eyebrow}</span>
        <span className="mt-0.5 block truncate text-[10px] font-extrabold text-white sm:text-sm">{title}</span>
        <span className="mt-1 hidden text-[11px] leading-4 text-white/45 sm:block">{description}</span>
      </span>
    </button>
  );
}

function SectionHeading({
  eyebrow, title, action, onAction,
}: {
  eyebrow: string;
  title: string;
  action?: string;
  onAction?: () => void;
}) {
  return (
    <div className="mb-4 flex items-end justify-between gap-3">
      <div>
        <p className="text-[10px] font-extrabold tracking-[.18em] text-spark-500">{eyebrow}</p>
        <h2 className="mt-1 text-xl font-extrabold tracking-tight text-white sm:text-2xl">{title}</h2>
      </div>
      {action && onAction && (
        <button type="button" onClick={onAction} className="inline-flex shrink-0 items-center gap-1 text-xs font-bold text-white/50 transition hover:text-white">
          {action} <ArrowUpRight className="h-3.5 w-3.5" />
        </button>
      )}
    </div>
  );
}

function Step({ number, title, description, onClick }: {
  number: string;
  title: string;
  description: string;
  onClick: () => void;
}) {
  return (
    <button type="button" onClick={onClick} className="flex w-full items-center gap-3 rounded-2xl border border-white/10 bg-[#17191e] p-3.5 text-left transition hover:border-spark-500/30">
      <span className="font-display text-sm font-black text-spark-500">{number}</span>
      <span className="min-w-0 flex-1">
        <span className="block text-sm font-bold text-white">{title}</span>
        <span className="mt-0.5 block text-xs text-white/45">{description}</span>
      </span>
      <ChevronRight className="h-4 w-4 shrink-0 text-white/35" />
    </button>
  );
}
