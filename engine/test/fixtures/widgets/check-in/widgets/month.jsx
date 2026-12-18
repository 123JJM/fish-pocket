import { VStack, HStack, ZStack, Spacer, Text, Icon, Button } from 'fishpocket/widget'
import { dayKey, streak, weeks } from '../streak.js'

const ACCENT = { light: '#F08A00', dark: '#FF9F0A' }

export async function load() {
  return { log: (await fishpocket.storage.get('log')) ?? {} }
}

export const actions = {
  async check({ now }) {
    const log = (await fishpocket.storage.get('log')) ?? {}
    await fishpocket.storage.set('log', { ...log, [dayKey(now)]: true })
  },
}

function Streak({ log, now }) {
  const done = log[dayKey(now)]
  return (
    <VStack alignment="leading" spacing={0} height="fill">
      <HStack spacing={4}>
        <Icon name="flame.fill" font="footnote" color={ACCENT} />
        <Text font="footnote" weight="semibold" color={ACCENT}>连续早起</Text>
      </HStack>
      <Spacer />
      <HStack alignment="firstTextBaseline" spacing={4}>
        <Text font={48} weight="bold" minimumScaleFactor={0.6}>{streak(log)}</Text>
        <Text font="subheadline" color="secondary">天</Text>
      </HStack>
      <Spacer />
      {done ? (
        <HStack spacing={4} height={30}>
          <Icon name="checkmark" font="footnote" weight="bold" color="secondary" />
          <Text font="footnote" color="secondary">今天打过了</Text>
        </HStack>
      ) : (
        <Button action="check">
          <Text font="footnote" weight="semibold" color="white" background={ACCENT} width="fill" height={30} cornerRadius={15} alignment="center">打卡</Text>
        </Button>
      )}
    </VStack>
  )
}

function Month({ log, now, width, height }) {
  const rows = weeks(now)
  const gap = 4
  const cell = Math.floor(Math.min((width - gap * 6) / 7, (height - gap * (rows.length - 1)) / rows.length))
  const today = new Date(now).getDate()
  const prefix = dayKey(now).slice(0, 8)
  return (
    <VStack spacing={gap}>
      {rows.map((row, i) => (
        <HStack key={i} spacing={gap}>
          {row.map((day, j) => {
            const done = day && log[prefix + String(day).padStart(2, '0')]
            return (
              <ZStack
                key={j}
                width={cell}
                height={cell}
                cornerRadius={cell * 0.3}
                background={!day ? 'clear' : done ? ACCENT : 'quaternary'}
                border={day === today && { color: ACCENT, width: 1.5 }}
                opacity={day > today ? 0.5 : 1}
              >
                {day && cell >= 22 && (
                  <Text font={12} weight="medium" color={done ? 'white' : 'secondary'}>{day}</Text>
                )}
              </ZStack>
            )
          })}
        </HStack>
      ))}
    </VStack>
  )
}

export default function Widget({ data, now, size }) {
  const { log } = data
  if (size.name === 'small') return <Streak log={log} now={now} />
  if (size.name === 'medium') {
    return (
      <HStack spacing={16}>
        <VStack width="fill" height="fill"><Streak log={log} now={now} /></VStack>
        <Month log={log} now={now} width={size.width * 0.55} height={size.height} />
      </HStack>
    )
  }
  const month = new Date(now).getMonth() + 1
  const prefix = dayKey(now).slice(0, 8)
  const count = Object.keys(log).filter((k) => k.startsWith(prefix)).length
  return (
    <VStack spacing={0}>
      <HStack>
        <Text font="headline">{month} 月</Text>
        <Spacer />
        <Text font="footnote" color="secondary">打卡 {count} 天，连续 {streak(log)} 天</Text>
      </HStack>
      <Spacer />
      <Month log={log} now={now} width={size.width} height={size.height - 80} />
      <Spacer />
      {log[dayKey(now)] ? (
        <Text font="subheadline" color="secondary" height={36}>今天打过了</Text>
      ) : (
        <Button action="check">
          <Text font="subheadline" weight="semibold" color="white" background={ACCENT} width="fill" height={36} cornerRadius={18} alignment="center">打卡</Text>
        </Button>
      )}
    </VStack>
  )
}
