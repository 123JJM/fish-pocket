// Whole days from `now` to a date written "2026-12-26". 0 is today, negative is past.
export function daysTo(date, now) {
  const [y, m, d] = date.split('-').map(Number)
  const today = new Date(now)
  return Math.round((Date.UTC(y, m - 1, d) - Date.UTC(today.getFullYear(), today.getMonth(), today.getDate())) / 86400000)
}

export function coming(days, now) {
  return days
    .map((day) => ({ ...day, left: daysTo(day.date, now) }))
    .filter((day) => day.left >= 0)
    .sort((a, b) => a.left - b.left)
}

export function dateText(date) {
  const [, m, d] = date.split('-').map(Number)
  return `${m} 月 ${d} 日`
}
