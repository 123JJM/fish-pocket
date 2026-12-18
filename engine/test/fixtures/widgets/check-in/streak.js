// Shared by the page (App.jsx) and the widget: both count the same way.

export function dayKey(time) {
  const d = time == null ? new Date() : new Date(time)
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

// Days in a row up to today, or up to yesterday while today is still open.
export function streak(log) {
  const d = new Date()
  if (!log[dayKey(d)]) d.setDate(d.getDate() - 1)
  let days = 0
  while (log[dayKey(d)]) {
    days += 1
    d.setDate(d.getDate() - 1)
  }
  return days
}

// The month `time` is in, as weeks of seven from Monday, null where a day belongs to another month.
export function weeks(time) {
  const d = new Date(time)
  const first = new Date(d.getFullYear(), d.getMonth(), 1)
  const count = new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate()
  const cells = Array((first.getDay() + 6) % 7).fill(null)
  for (let day = 1; day <= count; day++) cells.push(day)
  while (cells.length % 7) cells.push(null)
  return Array.from({ length: cells.length / 7 }, (_, i) => cells.slice(i * 7, i * 7 + 7))
}
