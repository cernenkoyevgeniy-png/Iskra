import test from 'node:test';
import assert from 'node:assert/strict';
import { filterPublicMatches } from '../src/lib/matchSearch.js';

const matches = [
  {
    id: 'm1',
    title: 'Открытый матч по волейболу',
    description: 'Любительская игра',
    sport_key: 'volleyball',
    organizer_name: 'Городская секция',
    venue_name: 'Спорткомплекс',
    venue_area: 'Сокол',
    city: 'Москва',
  },
  {
    id: 'm2',
    title: 'Вечерняя игра',
    description: 'Матч для начинающих',
    sport_key: 'basketball',
    organizer_name: 'Баскетбольный клуб',
    venue_name: 'Арена',
    venue_area: 'Хамовники',
    city: 'Москва',
  },
];

const labels = { volleyball: 'Волейбол', basketball: 'Баскетбол' };

test('returns original order when the query is empty', () => {
  assert.strictEqual(filterPublicMatches(matches, '  ', labels), matches);
});

test('searches by district case-insensitively', () => {
  assert.deepEqual(filterPublicMatches(matches, 'СОКОЛ', labels), [matches[0]]);
});

test('searches by localized sport label', () => {
  assert.deepEqual(filterPublicMatches(matches, 'баскетбол', labels), [matches[1]]);
});

test('normalizes ё and е', () => {
  const event = [{ ...matches[0], title: 'Матч в районе Ёлкино' }];
  assert.deepEqual(filterPublicMatches(event, 'елкино', labels), event);
});

test('returns no matches for absent text', () => {
  assert.deepEqual(filterPublicMatches(matches, 'плавание', labels), []);
});
