export type Profile = {
  id: string;
  nickname: string;
  avatar_url: string | null;
  bio: string;
  interests: string[];
  city: string | null;
  hidden_from_search: boolean;
  hidden_from_match: boolean;
  school: string | null;
  grade: string | null;
  show_school: boolean;
  dm_privacy: 'all' | 'matches' | 'none';
  created_at: string;
  updated_at: string;
};

export type DirectMessage = {
  id: string;
  sender_id: string;
  recipient_id: string;
  body: string;
  read_at: string | null;
  deleted_at: string | null;
  created_at: string;
};

export type Group = {
  id: string;
  name: string;
  avatar_url: string | null;
  description: string;
  created_by: string;
  created_at: string;
  is_public: boolean;
  city?: string | null;
  sport_key?: string | null;
};

export type GroupMember = {
  group_id: string;
  user_id: string;
  is_admin: boolean;
  joined_at: string;
};

export type GroupMessage = {
  id: string;
  group_id: string;
  sender_id: string;
  body: string;
  message_type?: 'user' | 'system';
  created_at: string;
};

export type Report = {
  id: string;
  reporter_id: string;
  reported_id: string;
  reason: string;
  status: string;
  created_at: string;
};

export const LAUNCH_CITY = 'Москва';

export const SPORT_CATEGORIES: { key: string; label: string }[] = [
  { key: 'volleyball', label: 'Волейбол' },
  { key: 'football', label: 'Футбол' },
  { key: 'basketball', label: 'Баскетбол' },
  { key: 'tennis', label: 'Теннис' },
  { key: 'table_tennis', label: 'Настольный теннис' },
  { key: 'badminton', label: 'Бадминтон' },
  { key: 'running', label: 'Бег' },
  { key: 'cycling', label: 'Велоспорт' },
  { key: 'swimming', label: 'Плавание' },
  { key: 'fitness', label: 'Фитнес' },
  { key: 'gym', label: 'Тренажёрный зал' },
  { key: 'boxing', label: 'Бокс' },
  { key: 'mma', label: 'ММА' },
  { key: 'wrestling', label: 'Борьба' },
  { key: 'martial_arts', label: 'Единоборства' },
  { key: 'skiing', label: 'Лыжный спорт' },
  { key: 'snowboarding', label: 'Сноуборд' },
  { key: 'skating', label: 'Катание на коньках' },
  { key: 'climbing', label: 'Скалолазание' },
  { key: 'hiking', label: 'Походы' },
  { key: 'athletics', label: 'Лёгкая атлетика' },
  { key: 'handball', label: 'Гандбол' },
  { key: 'rugby', label: 'Регби' },
  { key: 'hockey', label: 'Хоккей' },
  { key: 'figure_skating', label: 'Фигурное катание' },
  { key: 'dance', label: 'Танцы' },
  { key: 'yoga', label: 'Йога' },
  { key: 'crossfit', label: 'Кроссфит' },
  { key: 'multisport', label: 'Мультиспорт' },
];

export const INTEREST_CATEGORIES: { key: string; label: string }[] = [
  ...SPORT_CATEGORIES,
  { key: 'спорт', label: 'Спорт' },
  { key: 'игры', label: 'Игры' },
  { key: 'программирование', label: 'Программирование' },
  { key: 'музыка', label: 'Музыка' },
  { key: 'аниме', label: 'Аниме' },
  { key: 'волонтёрство', label: 'Волонтёрство' },
  { key: 'наука', label: 'Наука' },
  { key: 'книги', label: 'Книги' },
  { key: 'кино', label: 'Кино' },
  { key: 'рисование', label: 'Рисование' },
  { key: 'танцы', label: 'Танцы' },
  { key: 'фотография', label: 'Фотография' },
  { key: 'языки', label: 'Языки' },
  { key: 'путешествия', label: 'Путешествия' },
];

export const REPORT_REASONS = [
  'Спам или реклама',
  'Оскорбления или буллинг',
  'Неуместный контент',
  'Подделка профиля',
  'Другое',
];
