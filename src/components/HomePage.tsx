import { CalendarDays, MapPin, Search, Users, Handshake, ArrowUpRight, ShieldCheck } from 'lucide-react';
import { useAuth } from '@/lib/authContext';
import { LAUNCH_CITY } from '@/lib/types';
import Avatar from '@/components/Avatar';
import type { Tab } from '@/components/AppNav';

export default function HomePage({ onNavigate, onSelectSport }: { onNavigate: (tab: Tab) => void; onSelectSport: (sportKey: string) => void }) {
  const { profile } = useAuth();
  const nickname = profile?.nickname?.trim() || 'спортсмен';
  const visible = !profile?.hidden_from_search;
  const sports = [
    { key: 'volleyball', name: 'Волейбол', image: 'https://images.unsplash.com/photo-1592656094267-764a45160876?auto=format&fit=crop&w=720&q=85' },
    { key: 'basketball', name: 'Баскетбол', image: 'https://images.unsplash.com/photo-1546519638-68e109498ffc?auto=format&fit=crop&w=720&q=85' },
    { key: 'football', name: 'Футбол', image: 'https://images.unsplash.com/photo-1579952363873-27f3bade9f55?auto=format&fit=crop&w=720&q=85' },
  ];

  return (
    <div className="mx-auto max-w-6xl px-4 pb-10 pt-5 sm:px-6 sm:pt-8">
      <header className="mb-6 flex items-center justify-between gap-3">
        <div className="flex items-center gap-2.5">
          <span className="flex h-10 w-10 items-center justify-center rounded-2xl bg-spark-500 text-lg font-black text-white">И</span>
          <div>
            <p className="text-sm font-extrabold tracking-[0.16em] text-white">ISKRA <span className="text-spark-500">SPORT</span></p>
            <p className="text-[11px] text-white/40">Твой город. Твоя команда.</p>
          </div>
        </div>
        <button type="button" onClick={() => onNavigate('profile')} className="flex items-center gap-2 rounded-full border border-white/10 bg-white/[0.04] py-1.5 pl-1.5 pr-3 text-left hover:bg-white/[0.08]">
          <Avatar url={profile?.avatar_url ?? null} name={nickname} size="sm" />
          <span className="max-w-28 truncate text-xs font-semibold text-white/80">{nickname}</span>
        </button>
      </header>

      <section className="relative isolate overflow-hidden rounded-[2rem] border border-white/10 bg-[#191a1e]">
        <img src="https://images.unsplash.com/photo-1592656094267-764a45160876?auto=format&fit=crop&w=1800&q=90" alt="Волейбольный матч в спортивном зале" className="absolute inset-0 -z-20 h-full w-full object-cover object-center opacity-45" />
        <div className="absolute inset-0 -z-10 bg-gradient-to-r from-[#101114] via-[#101114]/90 to-[#101114]/25" />
        <div className="absolute inset-0 -z-10 bg-gradient-to-t from-[#101114]/85 via-transparent to-transparent" />
        <div className="max-w-2xl px-6 py-10 sm:px-10 sm:py-14">
          <div className="inline-flex items-center gap-2 rounded-full border border-spark-500/35 bg-black/35 px-3 py-1.5 text-[11px] font-bold uppercase tracking-[0.14em] text-orange-200">
            <MapPin className="h-3.5 w-3.5" /> {LAUNCH_CITY} · первый город
          </div>
          <p className="mt-6 text-sm font-semibold text-white/65">Привет, {nickname}</p>
          <h1 className="mt-2 max-w-xl text-4xl font-black leading-[1.05] tracking-tight text-white sm:text-6xl">Не хватает игроков?<span className="mt-1 block text-spark-500">Собери свою игру.</span></h1>
          <p className="mt-4 max-w-md text-sm leading-6 text-white/70 sm:text-base">Создай матч, найди команду и договорись о совместной тренировке. Спорт начинается с одного сообщения.</p>
          <div className="mt-7 flex flex-wrap gap-3">
            <button type="button" onClick={() => onNavigate('events')} className="inline-flex items-center justify-center gap-2 rounded-full bg-spark-500 px-6 py-3.5 text-sm font-extrabold text-white shadow-xl shadow-orange-950/30 transition hover:bg-orange-500"><CalendarDays className="h-4 w-4" /> Создать матч</button>
            <button type="button" onClick={() => onNavigate('people')} className="inline-flex items-center justify-center gap-2 rounded-full border border-white/25 bg-black/20 px-6 py-3.5 text-sm font-bold text-white transition hover:bg-white/10"><Search className="h-4 w-4" /> Найти игроков</button>
          </div>
        </div>
      </section>

      <section className="mt-7 grid gap-3 sm:grid-cols-2">
        <div className={visible ? "flex items-center gap-3 rounded-2xl border border-emerald-400/20 bg-emerald-400/[0.06] px-4 py-3.5" : "flex items-center gap-3 rounded-2xl border border-white/10 bg-white/[0.03] px-4 py-3.5"}>
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-spark-500/10 text-spark-400"><Search className="h-5 w-5" /></span>
          <div className="min-w-0 flex-1">
            <p className="text-sm font-bold text-white">{visible ? 'Тебя видно в поиске' : 'Твой профиль скрыт'}</p>
            <p className="mt-0.5 text-xs text-white/50">{visible ? 'Спортсмены Москвы могут найти твой профиль.' : 'Открой профиль, чтобы включить видимость.'}</p>
          </div>
          <button type="button" onClick={() => onNavigate('profile')} className="shrink-0 text-xs font-bold text-spark-400 hover:text-spark-300">Настроить</button>
        </div>
        <button type="button" onClick={() => onNavigate('communities')} className="flex items-center gap-3 rounded-2xl border border-white/10 bg-white/[0.03] px-4 py-3.5 text-left transition hover:border-spark-500/30 hover:bg-white/[0.06]">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-spark-500/10 text-spark-400"><Users className="h-5 w-5" /></span>
          <span className="min-w-0 flex-1"><span className="block text-sm font-bold text-white">Спортивные сообщества</span><span className="mt-0.5 block text-xs text-white/50">Найди людей со схожими интересами.</span></span>
          <ArrowUpRight className="h-4 w-4 text-white/35" />
        </button>
      </section>

      <section className="mt-9">
        <div className="mb-4 flex items-end justify-between gap-3">
          <div><p className="text-xs font-bold uppercase tracking-[0.16em] text-spark-500">Выбирай направление</p><h2 className="mt-1 text-2xl font-extrabold tracking-tight text-white">Во что играем?</h2></div>
          <button type="button" onClick={() => onNavigate('people')} className="inline-flex items-center gap-1 text-xs font-bold text-white/55 hover:text-white">Все виды спорта <ArrowUpRight className="h-3.5 w-3.5" /></button>
        </div>
        <div className="grid grid-cols-3 gap-3">
          {sports.map((sport) => (
            <button key={sport.name} type="button" onClick={() => onSelectSport(sport.key)} className="group relative isolate aspect-[4/5] overflow-hidden rounded-2xl border border-white/10 bg-white/5 text-left">
              <img src={sport.image} alt="" loading="lazy" className="absolute inset-0 -z-20 h-full w-full object-cover transition duration-500 group-hover:scale-105" />
              <div className="absolute inset-0 -z-10 bg-gradient-to-t from-black/90 via-black/15 to-transparent" />
              <span className="absolute bottom-3 left-3 right-2 text-sm font-extrabold text-white sm:bottom-4 sm:left-4 sm:text-lg">{sport.name}</span>
            </button>
          ))}
        </div>
      </section>

      <section className="mt-9 grid gap-3 sm:grid-cols-2">
        <button type="button" onClick={() => onNavigate('match')} className="group flex items-center gap-4 rounded-2xl border border-white/10 bg-[#191a1e] p-5 text-left transition hover:border-spark-500/30">
          <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl bg-spark-500/15 text-spark-400"><Handshake className="h-6 w-6" /></span>
          <span className="min-w-0 flex-1"><span className="block font-bold text-white">Найти спортивного партнёра</span><span className="mt-1 block text-xs text-white/50">Подбери человека для регулярных тренировок.</span></span>
          <ArrowUpRight className="h-4 w-4 text-white/35" />
        </button>
        <button type="button" onClick={() => onNavigate('events')} className="group flex items-center gap-4 rounded-2xl border border-white/10 bg-[#191a1e] p-5 text-left transition hover:border-spark-500/30">
          <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl bg-spark-500/15 text-spark-400"><CalendarDays className="h-6 w-6" /></span>
          <span className="min-w-0 flex-1"><span className="block font-bold text-white">Мои матчи</span><span className="mt-1 block text-xs text-white/50">Посмотри созданные и предложенные встречи.</span></span>
          <ArrowUpRight className="h-4 w-4 text-white/35" />
        </button>
      </section>

      <p className="mt-8 flex items-start gap-2 rounded-2xl border border-white/10 bg-white/[0.025] px-4 py-3 text-xs leading-5 text-white/45"><ShieldCheck className="mt-0.5 h-4 w-4 shrink-0 text-spark-500" />Публичные спортивные встречи проходят только после проверки площадки и подтверждения ответственного взрослого. Точные адреса и личные контакты не публикуются.</p>
    </div>
  );
}
