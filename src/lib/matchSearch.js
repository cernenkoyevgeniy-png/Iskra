function normalize(value) {
  return String(value ?? '')
    .normalize('NFKC')
    .toLocaleLowerCase('ru-RU')
    .replace(/ё/g, 'е')
    .trim();
}

export function filterPublicMatches(matches, query, sportLabels = {}) {
  const needle = normalize(query);
  if (!needle) return matches;

  return matches.filter((match) => {
    const values = [
      match.title,
      match.description,
      match.sport_key,
      sportLabels[match.sport_key],
      match.organizer_name,
      match.venue_name,
      match.venue_area,
      match.city,
    ];
    return values.some((value) => normalize(value).includes(needle));
  });
}
