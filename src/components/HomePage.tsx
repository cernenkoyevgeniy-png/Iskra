import { useEffect, useState, type ReactNode } from 'react';
import {
  ArrowRight, ArrowUpRight, CalendarDays, CheckCircle2, ChevronRight,
  Handshake, MapPin, MessageCircle, Search, ShieldCheck, Sparkles,
  Users, Zap,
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
  { name: 'Волейбол', key: 'volleyball', image: 'https://images.unsplash.com/photo-1592656094267-764a45160876?auto=format&fit=crop&w=900&q=85', note: 'Собери состав' },
  { name: 'Баскетбол', key: 'basketball', image: 'https://images.unsplash.com/photo-1546519638-68e109498ffc?auto=format&fit=crop&w=900&q=85', note: 'Найди игроков' },
  { name: 'Футбол', key: 'football', image: 'https://images.unsplash.com/photo-1579952363873-27f3bade9f55?auto=format&fit=crop&w=900&q=85', note: 'Играй вместе' },
  { name: 'Тренажёрный зал', key: 'gym', image: 'https://images.unsplash.com/photo-1534438327276-14e5300c3a48?auto=format&fit=crop&w=900&q=85', note: 'Тренируйся с кем-то' },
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

  useEffect(() => {
    let active = true;
    setRecommendationsLoading(true);
    setCommunitiesLoading(true);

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
      } else {
        setCommunities([]);
      }
      setCommunitiesLoading(false);
    });

    return () => { active = false; };
  }, [city, profile?.id]);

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

      <section className="iskra-home-hero relative isolate overflow-hidden rounded-[2rem] border border-white/10 bg-[#191a1e]">
        <img src="https://images.unsplash.com/photo-1592656094267-764a45160876?auto=format&fit=crop&w=1800&q=90" alt="Волейбольный матч в спортивном зале" className="absolute inset-0 -z-20 h-full w-full object-cover object-center opacity-45" />
        <div className="absolute inset-0 -z-10 bg-gradient-to-r from-[#101114] via-[#101114]/90 to-[#101114]/25" />
        <div className="absolute inset-0 -z-10 bg-gradient-to-t from-[#101114]/90 via-transparent to-transparent" />
        <div className="grid min-h-[370px] items-center gap-8 px-6 py-9 sm:px-10 sm:py-12 lg:grid-cols-[1.2fr_.8fr]">
          <div className="max-w-2xl">
            <div className="inline-flex items-center gap-2 rounded-full border border-spark-500/35 bg-black/35 px-3 py-1.5 text-[11px] font-bold uppercase tracking-[0.14em] text-orange-200">
              <Zap className="h-3.5 w-3.5" /> ТВОЯ СПОРТИВНАЯ СРЕДА · {city.toUpperCase()}
            </div>
            <p className="mt-6 text-sm font-semibold text-white/65">С возвращением, {nickname}</p>
            <h1 className="mt-2 max-w-xl text-4xl font-black leading-[1.02] tracking-tight text-white sm:text-6xl">
              Не тренируйся <span className="text-white/55">в одиночку.</span>
              <span className="mt-1 block text-spark-500">Найди своих.</span>
            </h1>
            <p className="mt-4 max-w-md text-sm leading-6 text-white/70 sm:text-base">
              Находи игроков, подбирай партнёров, вступай в спортивные сообщества и планируй тренировки вместе.
            </p>
            <div className="mt-7 flex flex-wrap gap-3">
              <button type="button" onClick={() => onNavigate('people')} className="inline-flex items-center justify-center gap-2 rounded-full bg-spark-500 px-6 py-3.5 text-sm font-extrabold text-white shadow-xl shadow-orange-950/30 transition hover:bg-orange-500">
                <Search className="h-4 w-4" /> Найти игроков <ArrowRight className="h-4 w-4" />
              </button>
              <button type="button" onClick={() => onNavigate('match')} className="inline-flex items-center justify-center gap-2 rounded-full border border-white/25 bg-black/25 px-5 py-3.5 text-sm font-bold text-white transition hover:bg-white/10">
                <Handshake className="h-4 w-4" /> Подобрать партнёра
              </button>
            </div>
          </div>
          <div className="hidden lg:block">
            <div className="ml-auto max-w-xs space-y-3">
              <div className="rounded-2xl border border-white/15 bg-black/35 p-4 shadow-2xl backdrop-blur-md">
                <div className="flex items-center justify-between">
                  <span className="text-xs font-bold uppercase tracking-wider text-white/55">Твой следующий шаг</span>
                  <Sparkles className="h-4 w-4 text-spark-400" />
                </div>
                <p className="mt-3 text-lg font-extrabold text-white">Найди команду под свой спорт</p>
                <p className="mt-1 text-xs leading-5 text-white/50">Начни с интересов в профиле — рекомендации станут точнее.</p>
                <button type="button" onClick={() => onNavigate('profile')} className="mt-4 inline-flex items-center gap-1.5 text-xs font-bold text-spark-300 hover:text-white">
                  Настроить интересы <ArrowUpRight className="h-3.5 w-3.5" />
                </button>
              </div>
              <div className="flex items-center gap-3 rounded-2xl border border-emerald-300/20 bg-emerald-950/45 p-4 backdrop-blur-md">
                <CheckCircle2 className="h-5 w-5 shrink-0 text-emerald-300" />
                <div>
                  <p className="text-sm font-bold text-white">{visible ? 'Профиль виден в поиске' : 'Профиль скрыт'}</p>
                  <p className="mt-0.5 text-xs text-white/50">{visible ? 'Другие спортсмены могут тебя найти.' : 'Измени видимость в настройках профиля.'}</p>
                </div>
              </div>
            </div>
          </div>
        </div>
      </section>

      <section className="mt-6 grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <QuickAction icon={<Search className="h-5 w-5" />} eyebrow="ОТКРЫТЬ ПОИСК" title="Игроки рядом" description="Найди людей по видам спорта и интересам." onClick={() => onNavigate('people')} />
        <QuickAction icon={<Handshake className="h-5 w-5" />} eyebrow="ПОДБОР" title="Спортивный партнёр" description="Посмотри взаимные рекомендации." onClick={() => onNavigate('match')} />
        <QuickAction icon={<Users className="h-5 w-5" />} eyebrow="СООБЩЕСТВА" title="Своя команда" description="Общайся и тренируйся вместе." onClick={() => onNavigate('communities')} />
        <QuickAction icon={<CalendarDays className="h-5 w-5" />} eyebrow="ПЛАНЫ" title="События" description="Предложи тренировку на проверку." onClick={() => onNavigate('events')} />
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
              <button type="button" onClick={() => onNavigate('profile')} className="inline-flex shrink-0 items-center justify-center gap-2 rounded-full bg-white/10 px-4 py-2.5 text-xs font-bold text-white hover:bg-white/15">Настроить профиль <ChevronRight className="h-4 w-4" /></button>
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
    <button type="button" onClick={onClick} className="group flex min-h-28 items-start gap-3 rounded-2xl border border-white/10 bg-[#17191e] p-4 text-left transition hover:-translate-y-0.5 hover:border-spark-500/35 hover:bg-[#1c1f25]">
      <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-spark-500/12 text-spark-300 transition group-hover:bg-spark-500 group-hover:text-white">{icon}</span>
      <span className="min-w-0">
        <span className="block text-[9px] font-extrabold tracking-[.16em] text-spark-400">{eyebrow}</span>
        <span className="mt-1 block text-sm font-extrabold text-white">{title}</span>
        <span className="mt-1 block text-[11px] leading-4 text-white/45">{description}</span>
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
