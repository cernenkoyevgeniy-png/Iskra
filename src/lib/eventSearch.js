function normalize(value) {
  return String(value ?? '')
    .normalize('NFKC')
    .toLocaleLowerCase('ru-RU')
    .replace(/ё/g, 'е')
    .trim();
}

export function filterPublicEvents(events, query, sportLabels = {}) {
  const needle = normalize(query);
  if (!needle) return events;

  return events.filter((event) => {
    const values = [
      event.title,
      event.description,
      event.sport_key,
      sportLabels[event.sport_key],
      event.organizer_name,
      event.venue_name,
      event.venue_area,
      event.city,
    ];
    return values.some((value) => normalize(value).includes(needle));
  });
}
