// What is saved, and what it means: the page and the home-screen widget both count with this.
import { t } from './i18n.js';

export const KEY = 'habits.v1';
export const COLORS = ['#34C759', '#3FA9F5', '#7A5AF8', '#FF9F0A', '#FF6B4A', '#FF4F8B', '#14B8A6', '#A2845E'];
export const EVERY_DAY = [0, 1, 2, 3, 4, 5, 6];

export const iso = (date) => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
export const parse = (text) => {
  const [y, m, d] = text.split('-').map(Number);
  return new Date(y, m - 1, d);
};
export const shift = (key, days) => {
  const date = parse(key);
  date.setDate(date.getDate() + days);
  return iso(date);
};
export const todayKey = () => iso(new Date());

export function seed() {
  const created = todayKey();
  return {
    habits: [
      { id: 'water', name: t.preset.water, emoji: '💧', color: '#3FA9F5', target: 8, days: EVERY_DAY, created },
      { id: 'read', name: t.preset.read, emoji: '📖', color: '#FF9F0A', target: 1, days: EVERY_DAY, created },
      { id: 'sleep', name: t.preset.sleep, emoji: '🌙', color: '#7A5AF8', target: 1, days: EVERY_DAY, created },
    ],
    log: {},
  };
}

/// What was saved, made safe to show: the agent may have written it.
export function read(saved) {
  try {
    if (saved && Array.isArray(saved.habits)) {
      return {
        habits: saved.habits.filter((habit) => habit && habit.id).map((habit) => ({
          id: String(habit.id),
          name: habit.name || '',
          emoji: habit.emoji || '✅',
          color: habit.color || COLORS[0],
          target: Math.max(1, Math.min(20, Number(habit.target) || 1)),
          days: Array.isArray(habit.days) && habit.days.length ? habit.days : EVERY_DAY,
          created: habit.created || todayKey(),
        })),
        log: saved.log && typeof saved.log === 'object' ? saved.log : {},
      };
    }
  } catch {}
  return seed();
}

export const countOn = (log, key, id) => log[key]?.[id] || 0;
export const isDue = (habit, key) => habit.days.includes(parse(key).getDay());
export const doneOn = (habit, log, key) => countOn(log, key, habit.id) >= habit.target;

/// Days in a row up to today. A day it was not due is skipped, and today not done yet does not
/// break it: there is still time.
export function streakOf(habit, log, today) {
  let run = 0;
  for (let key = today; key >= habit.created; key = shift(key, -1)) {
    if (doneOn(habit, log, key)) run++;
    else if (isDue(habit, key) && key !== today) break;
  }
  return run;
}

export function bestOf(habit, log, today) {
  let best = 0;
  let run = 0;
  for (let key = habit.created; key <= today; key = shift(key, 1)) {
    if (doneOn(habit, log, key)) best = Math.max(best, ++run);
    else if (isDue(habit, key) && key !== today) run = 0;
  }
  return best;
}

/// How much of a day's habits got done, 0 to 1: what the week strip draws.
export function dayShare(data, key) {
  const due = data.habits.filter((habit) => isDue(habit, key) && (habit.created <= key || countOn(data.log, key, habit.id) > 0));
  if (!due.length) return null;
  return due.reduce((sum, habit) => sum + Math.min(1, countOn(data.log, key, habit.id) / habit.target), 0) / due.length;
}
