// What is saved, and what it means: the page and the home-screen widget both count with this.
import { t } from './i18n.js';

export const KEY = 'days.v1';
export const COLORS = ['#4F6BFF', '#FF6B4A', '#F59E0B', '#10B981', '#8B5CF6', '#0EA5B7'];
export const DAY = 86400000;

export const today = () => {
  const now = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate());
};
export const iso = (date) => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
export const parse = (text) => {
  const [y, m, d] = text.split('-').map(Number);
  return new Date(y, m - 1, d);
};

/// Days from today: positive ahead, negative behind.
export const offset = (event) => Math.round((parse(event.date) - today()) / DAY);

export function seed() {
  const now = today();
  const saturday = new Date(now.getFullYear(), now.getMonth(), now.getDate() + ((6 - now.getDay() + 7) % 7));
  return [
    { id: 'new-year', title: t.seedNewYear, date: `${now.getFullYear() + 1}-01-01`, color: COLORS[0] },
    { id: 'weekend', title: t.seedWeekend, date: iso(saturday), color: COLORS[1] },
    { id: 'this-year', title: t.seedThisYear, date: `${now.getFullYear()}-01-01`, color: COLORS[3] },
  ];
}

/// What an earlier version saved still opens: a date that repeated every year becomes its next one.
export function read(saved) {
  try {
    if (Array.isArray(saved)) {
      return saved.filter((event) => event && event.id && event.date).map(({ id, title, date, color, yearly }) => {
        if (yearly) {
          const now = today();
          const day = parse(date);
          const next = new Date(now.getFullYear(), day.getMonth(), day.getDate());
          if (next < now) next.setFullYear(now.getFullYear() + 1);
          date = iso(next);
        }
        return { id: String(id), title: title || '', date, color: color || COLORS[0] };
      });
    }
  } catch {}
  return seed();
}

/// Ahead soonest first, then behind most recent first.
export function inOrder(events) {
  return [...events].sort((a, b) => {
    const x = offset(a), y = offset(b);
    if ((x >= 0) !== (y >= 0)) return x >= 0 ? -1 : 1;
    return Math.abs(x) - Math.abs(y);
  });
}
