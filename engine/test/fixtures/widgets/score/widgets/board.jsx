import { VStack, HStack, Spacer, Text, Timer, Icon, Circle, Button } from 'fishpocket/widget'

const EMPTY = { sides: [{ name: '左边', points: 0, sets: 0 }, { name: '右边', points: 0, sets: 0 }], startedAt: null }

export async function load() {
  return (await fishpocket.storage.get('game')) ?? EMPTY
}

async function change(edit) {
  const game = (await fishpocket.storage.get('game')) ?? EMPTY
  await fishpocket.storage.set('game', edit(game))
}

export const actions = {
  add: ({ args, now }) =>
    change((game) => ({
      startedAt: game.startedAt ?? now,
      sides: game.sides.map((s, i) => (i === args.side ? { ...s, points: Math.max(0, s.points + args.by) } : s)),
    })),
  // The set goes to whoever leads.
  endSet: () =>
    change((game) => {
      const [a, b] = game.sides
      const winner = a.points === b.points ? -1 : a.points > b.points ? 0 : 1
      return { ...game, sides: game.sides.map((s, i) => ({ ...s, points: 0, sets: s.sets + (i === winner ? 1 : 0) })) }
    }),
}

const COLORS = [{ light: '#D92D20', dark: '#FF6257' }, { light: '#175CD3', dark: '#5AA2FF' }]

function Side({ side, index, large }) {
  return (
    <VStack spacing={large ? 10 : 2} width="fill" height="fill" padding={large ? 12 : 8} cornerRadius={14} background="quaternary">
      <Text font="footnote" weight="medium" minimumScaleFactor={0.8}>{side.name}</Text>
      <Button action="add" args={{ side: index, by: 1 }}>
        <Text font={large ? 84 : 48} weight="bold" color={COLORS[index]} width="fill" height="fill" alignment="center" minimumScaleFactor={0.5}>{side.points}</Text>
      </Button>
      <HStack spacing={4} height={8}>
        {Array.from({ length: Math.min(side.sets, 6) }, (_, i) => <Circle key={i} color={COLORS[index]} width={6} height={6} />)}
      </HStack>
    </VStack>
  )
}

export default function Widget({ data, size }) {
  if (size.name === 'medium') {
    return (
      <HStack spacing={10}>
        <Side side={data.sides[0]} index={0} />
        <Side side={data.sides[1]} index={1} />
      </HStack>
    )
  }
  return (
    <VStack spacing={12}>
      <HStack>
        <Text font="headline">{data.sides.map((s) => s.sets).join(' : ')}</Text>
        <Spacer />
        {data.startedAt && <Icon name="clock" font="footnote" color="secondary" />}
        {data.startedAt && <Timer date={data.startedAt} countsDown={false} font="footnote" color="secondary" alignment="trailing" />}
      </HStack>
      <HStack spacing={12} height="fill">
        <Side side={data.sides[0]} index={0} large />
        <Side side={data.sides[1]} index={1} large />
      </HStack>
      <HStack spacing={12}>
        {[0, 1].map((i) => (
          <Button key={i} action="add" args={{ side: i, by: -1 }}>
            <Icon name="minus" color="secondary" width="fill" height={36} background="quaternary" cornerRadius={18} />
          </Button>
        ))}
        <Button action="endSet">
          <Text font="subheadline" weight="semibold" width="fill" height={36} background="quaternary" cornerRadius={18} alignment="center">这局结束</Text>
        </Button>
      </HStack>
    </VStack>
  )
}
