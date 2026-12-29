import { Search, MessageCircle, ShieldCheck, Users, Bell, Heart } from 'lucide-react';

const features = [
  {
    icon: Search,
    title: 'Поиск спортсменов',
    desc: 'Находи партнёров по виду спорта, уровню подготовки и общим целям.',
    accent: 'from-spark-500/25 to-spark-500/0',
    iconColor: 'text-spark-400',
  },
  {
    icon: Users,
    title: 'Спортивные сообщества',
    desc: 'Создавай команды и клубы, вступай в группы по волейболу, футболу, бегу и другим направлениям.',
    accent: 'from-spark-500/25 to-spark-500/0',
    iconColor: 'text-spark-400',
  },
  {
    icon: MessageCircle,
    title: 'Общение и координация',
    desc: 'Обсуждай тренировки и матчи в личных и групповых чатах.',
    accent: 'from-spark-500/25 to-spark-500/0',
    iconColor: 'text-spark-400',
  },
  {
    icon: Bell,
    title: 'Совместные активности',
    desc: 'Находи тренировки, игры и спортивные встречи в своём сообществе.',
    accent: 'from-spark-500/25 to-spark-500/0',
    iconColor: 'text-spark-400',
  },
  {
    icon: ShieldCheck,
    title: 'Контроль приватности',
    desc: 'Управляй видимостью профиля, сообщениями и взаимодействиями. Блокировки и жалобы доступны внутри приложения.',
    accent: 'from-spark-500/25 to-spark-500/0',
    iconColor: 'text-spark-400',
  },
  {
    icon: Heart,
    title: 'Спорт объединяет',
    desc: 'Собирай вокруг себя людей, которым интересны те же виды спорта и совместное развитие.',
    accent: 'from-spark-500/25 to-spark-500/0',
    iconColor: 'text-spark-400',
  },
];

export default function Features() {
  return (
    <section id="features" className="relative py-24 sm:py-32">
      <div className="mx-auto max-w-7xl px-5 sm:px-8">
        <div className="mx-auto max-w-2xl text-center">
          <span className="text-sm font-semibold uppercase tracking-wider text-spark-300">
            Возможности
          </span>
          <h2 className="mt-4 font-display text-3xl font-extrabold tracking-tight sm:text-4xl lg:text-5xl">
            Всё, чтобы <span className="text-gradient-spark">быть в игре</span>
          </h2>
          <p className="mt-5 text-lg text-white/65">
            На одной платформе можно находить спортсменов, развивать сообщества и оставаться на связи.
          </p>
        </div>

        <div className="mt-16 grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
          {features.map((f) => (
            <article
              key={f.title}
              className="card-hover group relative overflow-hidden rounded-3xl border border-white/10 bg-ink-900/60 p-7"
            >
              <div
                className={`pointer-events-none absolute -right-12 -top-12 h-40 w-40 rounded-full bg-gradient-to-br ${f.accent} blur-2xl transition-opacity duration-500 group-hover:opacity-100`}
              />
              <div className="relative">
                <div className="inline-flex h-12 w-12 items-center justify-center rounded-2xl border border-white/10 bg-white/5">
                  <f.icon className={`h-6 w-6 ${f.iconColor}`} />
                </div>
                <h3 className="mt-5 font-display text-xl font-bold">{f.title}</h3>
                <p className="mt-3 text-[15px] leading-relaxed text-white/65">{f.desc}</p>
              </div>
            </article>
          ))}
        </div>
      </div>
    </section>
  );
}
