import { VStack, HStack, Text, LineChart, Spacer } from 'fishpocket/widget'

const TEAL = { light: '#0E9C8C', dark: '#3FD0BF' }
const day = (ms) => new Date(ms).toLocaleDateString('sv-SE')

export async function load() {
  return { goal: await fishpocket.storage.get('goal'), days: (await fishpocket.storage.get('days')) ?? {} }
}

export default function Widget({ data, now, size }) {
  const span = size.name === 'small' ? 14 : 30
  const dates = Array.from({ length: span }, (_, i) => day(now - (span - 1 - i) * 86400000))
  const values = dates.map((date) => data.days[date] ?? null)
  const known = values.filter((value) => value !== null)
  if (!known.length) return <Text color="secondary" lineLimit={2} alignment="center">打开记下今天的体重</Text>
  const last = known.at(-1), change = Math.round((last - known[0]) * 10) / 10
  return (
    <VStack alignment="leading" spacing={6}>
      <HStack alignment="firstTextBaseline" spacing={3}>
        <Text font={28} weight="bold" minimumScaleFactor={0.7}>{last.toFixed(1)}</Text>
        <Text font="caption" color="secondary">kg</Text>
        <Spacer />
        <Text font="footnote" weight="semibold" color={TEAL}>{`${change > 0 ? '↑' : '↓'} ${Math.abs(change)}`}</Text>
      </HStack>
      <LineChart values={values} color={TEAL} fillColor={{ light: '#0E9C8C22', dark: '#3FD0BF33' }} lineWidth={size.name === 'large' ? 3 : 2} />
      {size.name !== 'small' && (
        <HStack>
          <Text font="caption2" color="secondary">{dates[0].slice(5).replace('-', '/')}</Text>
          <Spacer />
          <Text font="caption2" color="secondary">今天</Text>
        </HStack>
      )}
    </VStack>
  )
}
