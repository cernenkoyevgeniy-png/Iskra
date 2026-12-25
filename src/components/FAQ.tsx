import { useState } from 'react';
import { ChevronDown } from 'lucide-react';

const faqs = [
  {
    q: 'Какие виды спорта поддерживает ISKRA SPORT?',
    a: 'Платформа рассчитана на разные виды спорта: командные игры, индивидуальные дисциплины, фитнес и активный отдых. Набор активных сообществ будет зависеть от города запуска.',
  },
  {
    q: 'В каком городе запускается ISKRA SPORT?',
    a: 'Первый город запуска — Москва. По мере развития платформы список доступных городов будет расширяться.',
  },
  {
    q: 'Можно ли найти партнёра для тренировки?',
    a: 'Да. Выбери виды спорта и интересы в профиле, а затем ищи людей и сообщества с похожими целями.',
  },
  {
    q: 'Можно ли создать своё сообщество?',
    a: 'Да. Создай публичное или частное сообщество, выбери вид спорта, пригласи участников и общайся в групповом чате.',
  },
  {
    q: 'Можно ли общаться онлайн и встречаться офлайн?',
    a: 'Платформа поддерживает онлайн-общение и предназначена для поиска спортивных активностей. Перед встречей участники должны самостоятельно проверить условия и безопасность места.',
  },
  {
    q: 'Кто видит мои сообщения и данные?',
    a: 'Приватность зависит от настроек профиля и правил доступа. Используй блокировку и жалобы, не публикуй точный домашний адрес и личные данные.',
  },
  {
    q: 'Что делать, если кто-то нарушает правила?',
    a: 'Пожалуйся на профиль или сообщение и заблокируй пользователя. Жалобы передаются на рассмотрение модерации.',
  },
];

export default function FAQ() {
  const [open, setOpen] = useState<number | null>(0);

  return (
    <section id="faq" className="relative py-24 sm:py-32">
      <div className="mx-auto max-w-3xl px-5 sm:px-8">
        <div className="text-center">
          <span className="text-sm font-semibold uppercase tracking-wider text-spark-300">
            Вопросы
          </span>
          <h2 className="mt-4 font-display text-3xl font-extrabold tracking-tight sm:text-4xl lg:text-5xl">
            Частые <span className="text-gradient-spark">вопросы</span>
          </h2>
        </div>

        <div className="mt-12 space-y-3">
          {faqs.map((f, i) => {
            const isOpen = open === i;
            return (
              <div
                key={f.q}
                className={`overflow-hidden rounded-2xl border transition-colors duration-300 ${
                  isOpen ? 'border-spark-500/40 bg-ink-900/70' : 'border-white/10 bg-ink-900/40'
                }`}
              >
                <button
                  onClick={() => setOpen(isOpen ? null : i)}
                  className="flex w-full items-center justify-between gap-4 px-6 py-5 text-left"
                  aria-expanded={isOpen}
                >
                  <span className="font-display text-base font-semibold text-white sm:text-lg">
                    {f.q}
                  </span>
                  <ChevronDown
                    className={`h-5 w-5 shrink-0 text-spark-300 transition-transform duration-300 ${
                      isOpen ? 'rotate-180' : ''
                    }`}
                  />
                </button>
                <div
                  className={`grid transition-all duration-400 ease-out ${
                    isOpen ? 'grid-rows-[1fr] opacity-100' : 'grid-rows-[0fr] opacity-0'
                  }`}
                >
                  <div className="overflow-hidden">
                    <p className="px-6 pb-6 text-[15px] leading-relaxed text-white/65">{f.a}</p>
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </section>
  );
}
