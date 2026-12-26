import { Users, MessageCircle, User, ShieldCheck, Search, CalendarDays, House, Handshake, Trophy } from 'lucide-react';
import SparkMark from '@/components/SparkMark';

export type Tab = 'home' | 'match' | 'matches' | 'people' | 'communities' | 'events' | 'chats' | 'profile' | 'moderation';

export default function AppNav({
  tab, onChange, isModerator = false, newReportsCount = 0, unreadMessagesCount = 0, unreadMatchNotificationsCount = 0,
}: { tab: Tab; onChange: (t: Tab) => void; isModerator?: boolean; newReportsCount?: number; unreadMessagesCount?: number; unreadMatchNotificationsCount?: number }) {
  const items: { key: Tab; label: string; icon: typeof Users }[] = [
    { key: 'home', label: 'Главная', icon: House },
    { key: 'people', label: 'Найти', icon: Search },
    { key: 'match', label: 'Партнёр', icon: Handshake },
    { key: 'matches', label: 'Матчи', icon: Trophy },
    { key: 'communities', label: 'Сообщества', icon: Users },
    { key: 'events', label: 'События', icon: CalendarDays },
    { key: 'chats', label: 'Чаты', icon: MessageCircle },
    { key: 'profile', label: 'Профиль', icon: User },
    ...(isModerator ? [{ key: 'moderation' as Tab, label: 'Модерация', icon: ShieldCheck }] : []),
  ];

  return (
    <>
      <header className="iskra-desktop-nav sticky top-0 z-40 hidden border-b border-white/10 bg-ink-950/90 backdrop-blur-md lg:block">
        <div className="mx-auto flex max-w-6xl items-center justify-between px-6 py-3.5">
          <div className="flex items-center gap-2">
            <SparkMark className="h-7 w-7" />
            <span className="font-display text-lg font-extrabold tracking-tight">ISKRA <span className="text-spark-500">SPORT</span></span>
          </div>
          <nav aria-label="Основная навигация" className="flex items-center gap-1">
            {items.map((it) => (
              <button
                key={it.key}
                type="button"
                aria-current={tab === it.key ? 'page' : undefined}
                aria-label={it.key === 'moderation' && newReportsCount > 0 ? `Модерация, новых жалоб: ${newReportsCount}` : it.key === 'chats' && unreadMessagesCount > 0 ? `Чаты, непрочитанных сообщений: ${unreadMessagesCount}` : it.key === 'matches' && unreadMatchNotificationsCount > 0 ? `Матчи, новых уведомлений: ${unreadMatchNotificationsCount}` : undefined}
                onClick={() => onChange(it.key)}
                className={`inline-flex items-center gap-2 rounded-full px-4 py-2 text-sm font-semibold transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${tab === it.key ? 'bg-spark-500 text-white shadow-lg shadow-spark-500/20' : 'text-white/70 hover:bg-white/5 hover:text-white'}`}
              >
                <it.icon className="h-4 w-4" aria-hidden="true" />
                {it.label}
                {it.key === 'moderation' && newReportsCount > 0 && (
                  <span className="rounded-full bg-rose-500 px-2 py-0.5 text-[10px] font-bold leading-none text-white">
                    {newReportsCount > 99 ? '99+' : newReportsCount}
                  </span>
                )}
                {it.key === 'chats' && unreadMessagesCount > 0 && (
                  <span className="rounded-full bg-spark-500 px-2 py-0.5 text-[10px] font-bold leading-none text-white">
                    {unreadMessagesCount > 99 ? '99+' : unreadMessagesCount}
                  </span>
                )}
                {it.key === 'matches' && unreadMatchNotificationsCount > 0 && (
                  <span className="rounded-full bg-sky-500 px-2 py-0.5 text-[10px] font-bold leading-none text-white">
                    {unreadMatchNotificationsCount > 99 ? '99+' : unreadMatchNotificationsCount}
                  </span>
                )}
              </button>
            ))}
          </nav>
        </div>
      </header>
      <nav aria-label="Основная навигация" className="iskra-mobile-nav fixed inset-x-0 bottom-0 z-40 border-t border-white/10 bg-ink-950/96 backdrop-blur-md lg:hidden" style={{ paddingBottom: 'env(safe-area-inset-bottom)' }}>
        <div className="mx-auto flex max-w-2xl items-center justify-around gap-1 px-2 py-2">
          {items.map((it) => (
            <button
              key={it.key}
              type="button"
              aria-current={tab === it.key ? 'page' : undefined}
              aria-label={it.key === 'moderation' && newReportsCount > 0 ? `Модерация, новых жалоб: ${newReportsCount}` : it.key === 'matches' && unreadMatchNotificationsCount > 0 ? `Матчи, новых уведомлений: ${unreadMatchNotificationsCount}` : it.key === 'chats' && unreadMessagesCount > 0 ? `Чаты, непрочитанных сообщений: ${unreadMessagesCount}` : undefined}
              onClick={() => onChange(it.key)}
              className={`flex min-w-0 flex-1 flex-col items-center gap-0.5 rounded-xl py-2.5 text-[10px] font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${tab === it.key ? 'text-spark-500' : 'text-white/55'}`}
            >
              <span className="relative">
                <it.icon className={`h-5 w-5 ${tab === it.key ? 'scale-110' : ''} transition-transform`} aria-hidden="true" />
                {it.key === 'moderation' && newReportsCount > 0 && (
                  <span className="absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-rose-500 px-1 text-[9px] font-bold leading-none text-white">
                    {newReportsCount > 99 ? '99+' : newReportsCount}
                  </span>
                )}
                {it.key === 'chats' && unreadMessagesCount > 0 && (
                  <span className="absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-spark-500 px-1 text-[9px] font-bold leading-none text-white">
                    {unreadMessagesCount > 99 ? '99+' : unreadMessagesCount}
                  </span>
                )}
                {it.key === 'matches' && unreadMatchNotificationsCount > 0 && (
                  <span className="absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-sky-500 px-1 text-[9px] font-bold leading-none text-white">
                    {unreadMatchNotificationsCount > 99 ? '99+' : unreadMatchNotificationsCount}
                  </span>
                )}
              </span>
              <span className="truncate">{it.label}</span>
            </button>
          ))}
        </div>
      </nav>
    </>
  );
}
