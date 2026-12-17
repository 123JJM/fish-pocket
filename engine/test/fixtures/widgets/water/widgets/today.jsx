import { VStack, HStack, ZStack, Text, Icon, ProgressView, Button } from 'fishpocket/widget'

const dayKey = (ms) => new Date(ms).toLocaleDateString('sv-SE')   // 2026-12-18

export async function load() {
  return {
    goal: (await fishpocket.storage.get('goal')) ?? 2000,
    cups: (await fishpocket.storage.get('cups')) ?? {},
  }
}

export const actions = {
  async drink({ args, now }) {
    const cups = (await fishpocket.storage.get('cups')) ?? {}
    const key = dayKey(now)
    await fishpocket.storage.set('cups', { ...cups, [key]: Math.max(0, (cups[key] ?? 0) + args.ml) })
  },
}

function Add({ ml, height = 'fill' }) {
  return (
    <Button action="drink" args={{ ml }}>
      <HStack spacing={3} width="fill" height={height} background={{ light: '#E3F4FD', dark: '#12384C' }} cornerRadius={18}>
        <Icon name="plus" font="caption" weight="bold" color={{ light: '#0070A8', dark: '#7FD4FF' }} />
        <Text font="footnote" weight="semibold" color={{ light: '#0070A8', dark: '#7FD4FF' }}>{ml}</Text>
      </HStack>
    </Button>
  )
}

export default function Widget({ data, now, size }) {
  const drunk = data.cups[dayKey(now)] ?? 0
  const ring = (
    <ZStack>
      <ProgressView style="circular" value={drunk} total={data.goal} color="cyan" lineWidth={9} />
      <VStack spacing={0}>
        <Text font={size.name === 'small' ? 20 : 26} weight="bold">{drunk}</Text>
        <Text font={11} color="secondary">/ {data.goal}</Text>
      </VStack>
    </ZStack>
  )
  if (size.name === 'small') {
    return (
      <VStack spacing={10}>
        {ring}
        <Add ml={250} height={30} />
      </VStack>
    )
  }
  return (
    <HStack spacing={20}>
      {ring}
      <VStack alignment="leading" spacing={8} width="fill">
        <Text font="headline">{drunk >= data.goal ? '今天喝够了' : `还差 ${data.goal - drunk} 毫升`}</Text>
        <HStack spacing={8}>
          <Add ml={150} />
          <Add ml={250} />
        </HStack>
        <HStack spacing={8}>
          <Add ml={500} />
          <Button action="drink" args={{ ml: -250 }}>
            <Icon name="arrow.uturn.backward" font="footnote" color="secondary" width="fill" height="fill" background="quaternary" cornerRadius={18} />
          </Button>
        </HStack>
      </VStack>
    </HStack>
  )
}
