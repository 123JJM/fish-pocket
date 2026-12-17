import { VStack, HStack, Spacer, Text, Circle, Rectangle, ProgressView, Link } from 'fishpocket/widget'

export async function load() {
  return {
    entries: (await fishpocket.storage.get('entries')) ?? [],
    budget: (await fishpocket.storage.get('budget')) ?? 0,
  }
}

const COLORS = ['indigo', 'orange', 'teal', 'pink', 'gray']
const yuan = (n) => `¥${Math.round(n).toLocaleString('zh-CN')}`

// The four largest categories, the rest together.
function byCategory(entries) {
  const sums = {}
  for (const e of entries) sums[e.category] = (sums[e.category] ?? 0) + e.amount
  const sorted = Object.entries(sums).sort((a, b) => b[1] - a[1])
  const top = sorted.slice(0, 4)
  const rest = sorted.slice(4).reduce((sum, [, n]) => sum + n, 0)
  if (rest > 0) top.push(['其他', rest])
  return top.map(([name, amount], i) => ({ name, amount, color: COLORS[i] }))
}

function Bar({ parts, total, width }) {
  const room = width - 2 * (parts.length - 1)
  return (
    <HStack spacing={2} height={10} cornerRadius={5}>
      {parts.map((p) => <Rectangle key={p.name} color={p.color} width={(room * p.amount) / total} />)}
    </HStack>
  )
}

export default function Widget({ data, now, size }) {
  const d = new Date(now)
  const month = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`
  const entries = data.entries.filter((e) => e.date.startsWith(month))
  const total = entries.reduce((sum, e) => sum + e.amount, 0)
  const parts = byCategory(entries)
  const left = data.budget - total
  const over = data.budget > 0 && left < 0

  const summary = (
    <VStack alignment="leading" spacing={4} width="fill">
      <Text font="footnote" weight="medium" color="secondary">{d.getMonth() + 1} 月花了</Text>
      <Text font={32} weight="bold" minimumScaleFactor={0.6}>{yuan(total)}</Text>
    </VStack>
  )
  const budget = data.budget > 0 && (
    <VStack alignment="leading" spacing={6} width="fill">
      <ProgressView value={total} total={data.budget} color={over ? 'red' : 'indigo'} />
      <Text font="caption" color={over ? 'red' : 'secondary'}>{over ? `超支 ${yuan(-left)}` : `还能花 ${yuan(left)}`}</Text>
    </VStack>
  )

  if (size.name === 'small') {
    return (
      <VStack alignment="leading">
        {summary}
        <Spacer />
        {budget}
      </VStack>
    )
  }
  if (size.name === 'medium') {
    return (
      <HStack spacing={20}>
        <VStack alignment="leading" width="fill">
          {summary}
          <Spacer />
          {budget}
        </VStack>
        <VStack spacing={7} width="fill">
          {parts.map((p) => (
            <HStack key={p.name} spacing={6}>
              <Circle color={p.color} width={8} height={8} />
              <Text font="caption" width="fill">{p.name}</Text>
              <Text font="caption" weight="medium">{yuan(p.amount)}</Text>
            </HStack>
          ))}
        </VStack>
      </HStack>
    )
  }
  return (
    <VStack alignment="leading" spacing={14}>
      {summary}
      {total > 0 && <Bar parts={parts} total={total} width={size.width} />}
      <VStack spacing={0} height="fill">
        {parts.map((p) => (
          <Link key={p.name} to={`#/category/${encodeURIComponent(p.name)}`}>
            <HStack spacing={8} height="fill">
              <Circle color={p.color} width={10} height={10} />
              <Text font="subheadline" width="fill">{p.name}</Text>
              <Text font="footnote" color="secondary">{Math.round((p.amount / total) * 100)}%</Text>
              <Text font="subheadline" weight="medium" width={72} alignment="trailing">{yuan(p.amount)}</Text>
            </HStack>
          </Link>
        ))}
        {parts.length === 0 && <Text font="subheadline" color="secondary">这个月还没记账</Text>}
      </VStack>
      {budget}
    </VStack>
  )
}
