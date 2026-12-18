import { VStack, HStack, Spacer, Divider, Text, Timer, Icon, Link } from 'fishpocket/widget'

const MINUTE = 60 * 1000
const HOUR = 60 * MINUTE

export async function load() {
  const meetings = (await fishpocket.storage.get('meetings')) ?? []
  return {
    meetings: meetings
      .map((m) => ({ ...m, start: Date.parse(m.start), end: Date.parse(m.end) }))
      .sort((a, b) => a.start - b.start),
  }
}

// The picture changes an hour before a meeting, when it starts, when it ends, and on every full
// hour before it ("3 小时后").
export function redrawAt({ data, now }) {
  const times = []
  for (const m of data.meetings.filter((m) => m.end > now).slice(0, 4)) {
    for (let t = m.start; t > now && m.start - t < 24 * HOUR; t -= HOUR) times.push(t)
    times.push(m.end)
  }
  return times
}

const clock = (ms) => {
  const d = new Date(ms)
  return `${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}`
}

function day(ms, now) {
  const days = Math.round((new Date(ms).setHours(0, 0, 0, 0) - new Date(now).setHours(0, 0, 0, 0)) / (24 * HOUR))
  if (days === 0) return '今天'
  if (days === 1) return '明天'
  return `周${'日一二三四五六'[new Date(ms).getDay()]}`
}

// "进行中 24:10", "还有 42:10", or "3 小时后".
function When({ meeting, now }) {
  const color = { light: '#0A6CFF', dark: '#5AA9FF' }
  if (meeting.start <= now) {
    return (
      <HStack spacing={4}>
        <Text font="footnote" weight="medium" color="green">进行中</Text>
        <Timer date={meeting.end} font="footnote" weight="medium" color="green" />
      </HStack>
    )
  }
  if (meeting.start - now <= HOUR) {
    return (
      <HStack spacing={4}>
        <Text font="footnote" weight="medium" color="orange">还有</Text>
        <Timer date={meeting.start} font="footnote" weight="medium" color="orange" />
      </HStack>
    )
  }
  const hours = Math.floor((meeting.start - now) / HOUR)
  const text = hours < 24 ? `${hours} 小时后` : day(meeting.start, now)
  return <Text font="footnote" weight="medium" color={color}>{text}</Text>
}

function Next({ meeting, now }) {
  return (
    <VStack alignment="topLeading" spacing={1} width="fill" height="fill">
      <When meeting={meeting} now={now} />
      <Text font={26} weight="bold">{clock(meeting.start)}</Text>
      <Text font="subheadline" weight="semibold" lineLimit={2}>{meeting.title}</Text>
      <Spacer />
      <HStack spacing={4}>
        <Icon name="mappin.and.ellipse" font="caption" color="secondary" />
        <Text font="caption" color="secondary">{meeting.room}</Text>
      </HStack>
    </VStack>
  )
}

export default function Widget({ data, now, size }) {
  const [next, ...later] = data.meetings.filter((m) => m.end > now)
  if (!next) {
    return (
      <VStack spacing={6}>
        <Icon name="checkmark.circle" font="title" color="green" />
        <Text font="subheadline" color="secondary">没有会了</Text>
      </VStack>
    )
  }
  if (size.name === 'small') {
    return (
      <Link to={`#/meeting/${next.id}`}>
        <Next meeting={next} now={now} />
      </Link>
    )
  }
  return (
    <HStack spacing={14}>
      <Link to={`#/meeting/${next.id}`}>
        <Next meeting={next} now={now} />
      </Link>
      <Divider />
      <VStack alignment="topLeading" spacing={7} width="fill" height="fill">
        {later.slice(0, 3).map((m) => (
          <Link key={m.id} to={`#/meeting/${m.id}`}>
            <VStack alignment="leading" spacing={1} width="fill">
              <Text font="footnote" weight="medium">{m.title}</Text>
              <Text font="caption2" color="secondary">{`${day(m.start, now)} ${clock(m.start)}–${clock(m.end)}`}</Text>
            </VStack>
          </Link>
        ))}
        {later.length === 0 && <Text font="footnote" color="secondary">后面没有会了</Text>}
      </VStack>
    </HStack>
  )
}
