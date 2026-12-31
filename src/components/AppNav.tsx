import { useEffect, useRef, useState } from 'react';
import { Users, MessageCircle, User, ShieldCheck, Search, CalendarDays, House, Handshake, Trophy, MoreHorizontal, Bell } from 'lucide-react';
import SparkMark from '@/components/SparkMark';

export type Tab = 'home' | 'match' | 'matches' | 'people' | 'communities' | 'events' | 'chats' | 'activity' | 'profile' | 'moderation';

type NavItem = { key: Tab; label: string; icon: typeof Users };

const PRIMARY_MOBILE_TABS: Tab[] = ['home', 'people', 'match', 'matches', 'chats', 'activity'];

function countLabel(value: number): string {
  return value > 99 ? '99+' : String(value);
}

export default function AppNav({
  tab, onChange, isModerator = false, newReportsCount = 0, unreadMessagesCount = 0, unreadMatchNotificationsCount = null, unreadActivityCount = null,
}: {
  tab: Tab;
  onChange: (t: Tab) => void;
  isModerator?: boolean;
  newReportsCount?: number;
  unreadMessagesCount?: number | null;
  unreadMatchNotificationsCount?: number | null;
  unreadActivityCount?: number | null;
}) {
  const [moreOpen, setMoreOpen] = useState(false);
  const moreTriggerRef = useRef<HTMLButtonElement>(null);
  const firstMoreItemRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!moreOpen) return;
    firstMoreItemRef.current?.focus();
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setMoreOpen(false);
        moreTriggerRef.current?.focus();
      }
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [moreOpen]);

  const items: NavItem[] = [
    { key: 'home', label: 'Главная', icon: House },
    { key: 'people', label: 'Найти', icon: Search },
    { key: 'match', label: 'Партнёр', icon: Handshake },
    { key: 'matches', label: 'Матчи', icon: Trophy },
    { key: 'communities', label: 'Сообщества', icon: Users },
    { key: 'events', label: 'События', icon: CalendarDays },
    { key: 'chats', label: 'Чаты', icon: MessageCircle },
    { key: 'activity', label: 'Активность', icon: Bell },
    { key: 'profile', label: 'Профиль', icon: User },
    ...(isModerator ? [{ key: 'moderation' as Tab, label: 'Модерация', icon: ShieldCheck }] : []),
  ];

  const primaryItems = items.filter((item) => PRIMARY_MOBILE_TABS.includes(item.key));
  const moreItems = items.filter((item) => !PRIMARY_MOBILE_TABS.includes(item.key));
  const moreIsActive = moreItems.some((item) => item.key === tab);

  const accessibleLabel = (key: Tab): string | undefined => {
    if (key === 'moderation' && newReportsCount > 0) return `Модерация, новых жалоб: ${newReportsCount}`;
    if (key === 'chats' && unreadMessagesCount === null) return 'Чаты, количество непрочитанных сообщений временно недоступно';
    if (key === 'chats' && typeof unreadMessagesCount === 'number' && unreadMessagesCount > 0) {
      return `Чаты, непрочитанных сообщений: ${unreadMessagesCount}`;
    }
    if (key === 'matches' && unreadMatchNotificationsCount === null) return 'Матчи, количество непрочитанных уведомлений временно недоступно';
    if (key === 'matches' && typeof unreadMatchNotificationsCount === 'number' && unreadMatchNotificationsCount > 0) {
      return `Матчи, новых уведомлений: ${unreadMatchNotificationsCount}`;
    }
    if (key === 'activity' && unreadActivityCount === null) return 'Активность, количество новых уведомлений временно недоступно';
    if (key === 'activity' && typeof unreadActivityCount === 'number' && unreadActivityCount > 0) {
      return `Активность, новых уведомлений: ${unreadActivityCount}`;
    }
    return undefined;
  };

  const closeMoreMenu = () => {
    setMoreOpen(false);
    moreTriggerRef.current?.focus();
  };

  const selectTab = (nextTab: Tab) => {
    closeMoreMenu();
    onChange(nextTab);
  };

  const renderBadge = (key: Tab, mobile = false) => {
    if (key === 'moderation' && newReportsCount > 0) {
      return (
        <span className={mobile
          ? 'absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-rose-500 px-1 text-[9px] font-bold leading-none text-white'
          : 'rounded-full bg-rose-500 px-2 py-0.5 text-[10px] font-bold leading-none text-white'}>
          {countLabel(newReportsCount)}
        </span>
      );
    }
    if (key === 'chats' && unreadMessagesCount === null) {
      return (
        <span
          title="Не удалось загрузить количество непрочитанных сообщений"
          aria-hidden="true"
          className={mobile
            ? 'absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-amber-500 px-1 text-[9px] font-bold leading-none text-ink-950'
            : 'rounded-full bg-amber-500 px-2 py-0.5 text-[10px] font-bold leading-none text-ink-950'}
        >
          ?
        </span>
      );
    }
    if (key === 'chats' && typeof unreadMessagesCount === 'number' && unreadMessagesCount > 0) {
      return (
        <span className={mobile
          ? 'absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-spark-500 px-1 text-[9px] font-bold leading-none text-white'
          : 'rounded-full bg-spark-500 px-2 py-0.5 text-[10px] font-bold leading-none text-white'}>
          {countLabel(unreadMessagesCount)}
        </span>
      );
    }
    if (key === 'matches' && unreadMatchNotificationsCount === null) {
      return (
        <span
          title="Не удалось загрузить количество непрочитанных уведомлений"
          aria-hidden="true"
          className={mobile
            ? 'absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-amber-500 px-1 text-[9px] font-bold leading-none text-ink-950'
            : 'rounded-full bg-amber-500 px-2 py-0.5 text-[10px] font-bold leading-none text-ink-950'}
        >
          ?
        </span>
      );
    }
    if (key === 'matches' && typeof unreadMatchNotificationsCount === 'number' && unreadMatchNotificationsCount > 0) {
      return (
        <span className={mobile
          ? 'absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-sky-500 px-1 text-[9px] font-bold leading-none text-white'
          : 'rounded-full bg-sky-500 px-2 py-0.5 text-[10px] font-bold leading-none text-white'}>
          {countLabel(unreadMatchNotificationsCount)}
        </span>
      );
    }
    if (key === 'activity' && unreadActivityCount === null) {
      return (
        <span title="Не удалось загрузить количество новых событий" aria-hidden="true" className={mobile
          ? 'absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-amber-500 px-1 text-[9px] font-bold leading-none text-ink-950'
          : 'rounded-full bg-amber-500 px-2 py-0.5 text-[10px] font-bold leading-none text-ink-950'}>?</span>
      );
    }
    if (key === 'activity' && typeof unreadActivityCount === 'number' && unreadActivityCount > 0) {
      return (
        <span className={mobile
          ? 'absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-spark-500 px-1 text-[9px] font-bold leading-none text-white'
          : 'rounded-full bg-spark-500 px-2 py-0.5 text-[10px] font-bold leading-none text-white'}>
          {countLabel(unreadActivityCount)}
        </span>
      );
    }
    return null;
  };

  return (
    <>
      <header className="iskra-desktop-nav sticky top-0 z-40 hidden border-b border-white/10 bg-ink-950/90 backdrop-blur-md lg:block">
        <div className="mx-auto flex max-w-6xl items-center justify-between px-6 py-3.5">
          <div className="flex items-center gap-2">
            <SparkMark className="h-7 w-7" />
            <span className="font-display text-lg font-extrabold tracking-tight">ISKRA <span className="text-spark-500">SPORT</span></span>
          </div>
          <nav aria-label="Основная навигация" className="flex items-center gap-1">
            {items.map((item) => (
              <button
                key={item.key}
                type="button"
                aria-current={tab === item.key ? 'page' : undefined}
                aria-label={accessibleLabel(item.key)}
                onClick={() => onChange(item.key)}
                className={`inline-flex items-center gap-2 rounded-full px-4 py-2 text-sm font-semibold transition-all focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${tab === item.key ? 'bg-spark-500 text-white shadow-lg shadow-spark-500/20' : 'text-white/70 hover:bg-white/5 hover:text-white'}`}
              >
                <item.icon className="h-4 w-4" aria-hidden="true" />
                {item.label}
                {renderBadge(item.key)}
              </button>
            ))}
          </nav>
        </div>
      </header>

      <nav
        aria-label="Основная навигация"
        className="iskra-mobile-nav fixed inset-x-0 bottom-0 z-40 border-t border-white/10 bg-ink-950/96 backdrop-blur-md lg:hidden"
        style={{ paddingBottom: 'env(safe-area-inset-bottom)' }}
      >
        <div className="mx-auto flex max-w-2xl items-center justify-around gap-1 px-2 py-2">
          {primaryItems.map((item) => (
            <button
              key={item.key}
              type="button"
              aria-current={tab === item.key ? 'page' : undefined}
              aria-label={accessibleLabel(item.key)}
              onClick={() => selectTab(item.key)}
              className={`flex min-w-0 flex-1 flex-col items-center gap-0.5 rounded-xl py-2.5 text-[10px] font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${tab === item.key ? 'text-spark-500' : 'text-white/55'}`}
            >
              <span className="relative">
                <item.icon className={`h-5 w-5 transition-transform ${tab === item.key ? 'scale-110' : ''}`} aria-hidden="true" />
                {renderBadge(item.key, true)}
              </span>
              <span className="truncate">{item.label}</span>
            </button>
          ))}
          <button
            type="button"
            ref={moreTriggerRef}
            id="iskra-mobile-more-trigger"
            aria-label={newReportsCount > 0 ? `Ещё разделы, новых жалоб: ${newReportsCount}` : 'Ещё разделы'}
            aria-expanded={moreOpen}
            aria-controls="iskra-mobile-more-menu"
            aria-current={moreIsActive ? 'page' : undefined}
            onClick={() => setMoreOpen((open) => !open)}
            className={`relative flex min-w-0 flex-1 flex-col items-center gap-0.5 rounded-xl py-2.5 text-[10px] font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${moreIsActive || moreOpen ? 'text-spark-500' : 'text-white/55'}`}
          >
            <span className="relative">
              <MoreHorizontal className={`h-5 w-5 transition-transform ${moreOpen ? 'scale-110' : ''}`} aria-hidden="true" />
              {isModerator && newReportsCount > 0 && (
                <span className="absolute -right-2 -top-2 flex min-h-4 min-w-4 items-center justify-center rounded-full bg-rose-500 px-1 text-[9px] font-bold leading-none text-white">
                  {countLabel(newReportsCount)}
                </span>
              )}
            </span>
            <span>Ещё</span>
          </button>
        </div>
      </nav>

      {moreOpen && (
        <button
          type="button"
          tabIndex={-1}
          aria-label="Закрыть дополнительную навигацию"
          onClick={closeMoreMenu}
          className="fixed inset-0 z-[39] bg-transparent lg:hidden"
        />
      )}
      <nav
        id="iskra-mobile-more-menu"
        aria-label="Дополнительные разделы"
        className={`fixed left-1/2 z-50 w-[min(360px,calc(100vw-24px))] -translate-x-1/2 grid-cols-2 gap-2 rounded-2xl border border-white/10 bg-ink-900 p-3 shadow-2xl backdrop-blur-xl lg:hidden ${moreOpen ? 'grid' : 'hidden'}`}
        style={{ bottom: 'calc(env(safe-area-inset-bottom) + 5.5rem)' }}
      >
        {moreItems.map((item, index) => (
          <button
            key={item.key}
            ref={index === 0 ? firstMoreItemRef : undefined}
            type="button"
            aria-current={tab === item.key ? 'page' : undefined}
            aria-label={accessibleLabel(item.key)}
            onClick={() => selectTab(item.key)}
            className={`relative flex min-h-12 items-center gap-2 rounded-xl border px-3 py-3 text-left text-sm font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-spark-400 ${tab === item.key ? 'border-spark-500/30 bg-spark-500/15 text-spark-500' : 'border-white/5 bg-white/[0.03] text-white/75 hover:bg-white/[0.08]'}`}
          >
            <item.icon className="h-4 w-4 shrink-0" aria-hidden="true" />
            <span className="min-w-0 flex-1 truncate">{item.label}</span>
            {renderBadge(item.key, true)}
          </button>
        ))}
      </nav>
    </>
  );
}
