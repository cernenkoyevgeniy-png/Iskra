import test from 'node:test';
import assert from 'node:assert/strict';
import { filterPublicEvents } from '../src/lib/eventSearch.js';

const events = [
  {
    id: '1',
    title: 'Открытая тренировка',
    description: 'Любительский волейбол',
    sport_key: 'volleyball',
    organizer_name: 'Городская секция',
    venue_name: 'Спорткомплекс',
    venue_area: 'Сокол',
    city: 'Москва',
  },
  {
    id: '2',
    title: 'Вечерняя игра',
    description: 'Игра для начинающих',
    sport_key: 'basketball',
    organizer_name: 'Баскетбольный клуб',
    venue_name: 'Арена',
    venue_area: 'Хамовники',
    city: 'Москва',
  },
];

const labels = { volleyball: 'Волейбол', basketball: 'Баскетбол' };

test('returns the original result order for an empty query', () => {
  assert.strictEqual(filterPublicEvents(events, '   ', labels), events);
});

test('finds events by district / venue area without case sensitivity', () => {
  assert.deepEqual(filterPublicEvents(events, 'СОКОЛ', labels), [events[0]]);
});

test('finds events by the Russian sport label', () => {
  assert.deepEqual(filterPublicEvents(events, 'баскетбол', labels), [events[1]]);
});

test('normalizes ё and е consistently', () => {
  const withYo = [{ ...events[0], title: 'Ёлочный спортивный турнир' }];
  assert.deepEqual(filterPublicEvents(withYo, 'елочный', labels), withYo);
});

test('returns no results for a query that is not present', () => {
  assert.deepEqual(filterPublicEvents(events, 'плавание', labels), []);
});
