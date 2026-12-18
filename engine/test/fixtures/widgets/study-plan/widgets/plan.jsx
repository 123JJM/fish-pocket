import { VStack, HStack, ZStack, Spacer, Text, Timer, Icon, ProgressView, Button, Rectangle, Link } from 'fishpocket/widget'

const ACCENT = { light: '#8A3FC7', dark: '#C98BF5' }
const SUBJECT = { 会计: 'purple', 税法: 'teal', 英语: 'orange' }

const dayKey = (ms) => {
  const d = new Date(ms)
  return [d.getFullYear(), d.getMonth() + 1, d.getDate()].map((n) => String(n).padStart(2, '0')).join('-')
}

export async function load() {
  const [plan, exam, session] = await Promise.all(['plan', 'exam', 'session'].map((key) => fishpocket.storage.get(key)))
  return { plan: plan ?? {}, exam, session }
}

export const actions = {
  async start({ args, now }) {
    await fishpocket.storage.set('session', { task: args.id, startedAt: now })
  },
  async finish({ args, now }) {
    const plan = (await fishpocket.storage.get('plan')) ?? {}
    const key = dayKey(now)
    await fishpocket.storage.set('plan', { ...plan, [key]: (plan[key] ?? []).map((t) => (t.id === args.id ? { ...t, done: true } : t)) })
    await fishpocket.storage.remove('session')
  },
}

function Task({ task, session }) {
  const running = session?.task === task.id && !task.done
  return (
    <HStack spacing={8} width="fill">
      <Rectangle color={task.done ? 'quaternary' : SUBJECT[task.subject] ?? 'gray'} width={3} height={30} cornerRadius={2} />
      <Link to={`#/task/${task.id}`}>
        <VStack alignment="leading" spacing={1} width="fill">
          <Text font="subheadline" weight="medium" color={task.done ? 'secondary' : 'primary'}>{task.title}</Text>
          <Text font="caption2" color="secondary">{task.subject} · {task.minutes} 分钟</Text>
        </VStack>
      </Link>
      {running && <Timer date={session.startedAt} countsDown={false} font="footnote" weight="semibold" color={ACCENT} alignment="trailing" />}
      {task.done ? (
        <Icon name="checkmark.circle.fill" font="title3" color="tertiary" width={32} height={32} />
      ) : (
        <Button action={running ? 'finish' : 'start'} args={{ id: task.id }}>
          <Icon name={running ? 'stop.circle.fill' : 'play.circle'} font="title3" color={ACCENT} width={32} height={32} />
        </Button>
      )}
    </HStack>
  )
}

export default function Widget({ data, now, size }) {
  const tasks = data.plan[dayKey(now)] ?? []
  const done = tasks.filter((t) => t.done).length
  const left = data.exam && Math.ceil((new Date(`${data.exam.date}T00:00`) - now) / 86400000)
  const open = tasks.filter((t) => !t.done)

  if (size.name === 'small') {
    return (
      <VStack alignment="topLeading" spacing={4}>
        <HStack spacing={8}>
          <ZStack width={40} height={40}>
            <ProgressView style="circular" value={done} total={tasks.length} color={ACCENT} lineWidth={5} />
            <Text font={12} weight="semibold">{done}/{tasks.length}</Text>
          </ZStack>
          {left > 0 && (
            <VStack alignment="leading" spacing={0}>
              <Text font="caption2" color="secondary">离考试</Text>
              <Text font="subheadline" weight="semibold">{left} 天</Text>
            </VStack>
          )}
        </HStack>
        <Spacer />
        <Text font="caption2" color="secondary">{open[0] ? '接下来' : '今天学完了'}</Text>
        {open[0] && <Text font="footnote" weight="semibold" lineLimit={2}>{open[0].title}</Text>}
      </VStack>
    )
  }
  // Below the header and the bar, rows of 33 with the spacing above each.
  const spacing = size.name === 'medium' ? 8 : 12
  const room = Math.floor((size.height - 20 - spacing) / (33 + spacing))
  const rows = size.name === 'medium' ? open.slice(0, room) : tasks.slice(0, room)
  return (
    <VStack alignment="topLeading" spacing={spacing}>
      <HStack>
        <Text font="footnote" weight="semibold" color={ACCENT}>今天 {done}/{tasks.length}</Text>
        <Spacer />
        {left > 0 && <Text font="footnote" color="secondary">{data.exam.name}还有 {left} 天</Text>}
      </HStack>
      <ProgressView value={done} total={tasks.length} color={ACCENT} lineWidth={4} />
      {rows.map((t) => <Task key={t.id} task={t} session={data.session} />)}
      {open.length === 0 && <Text font="subheadline" color="secondary">今天的都学完了</Text>}
    </VStack>
  )
}
