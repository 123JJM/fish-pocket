import { VStack, HStack, Spacer, Text } from 'fishpocket/widget'
import { coming, dateText } from '../days.js'

export async function load() {
  return (await fishpocket.storage.get('days')) ?? []
}

const PINK = { light: '#E5193F', dark: '#FF6482' }
const BACKGROUND = { light: '#FFF1F3', dark: '#2A1418' }

export default function Widget({ data, now, size }) {
  const [next, ...others] = coming(data, now)
  if (!next) {
    return (
      <VStack background={BACKGROUND}>
        <Text font="subheadline" color="secondary" lineLimit={2} alignment="center">加一个要等的日子</Text>
      </VStack>
    )
  }
  const main = (
    <VStack alignment="topLeading" spacing={2} width="fill" height="fill">
      <Text font="subheadline" weight="semibold">{next.name}</Text>
      <Text font="caption" color="secondary">{dateText(next.date)}</Text>
      <Spacer />
      <HStack alignment="firstTextBaseline" spacing={4}>
        <Text font={next.left === 0 ? 40 : 56} weight="bold" color={PINK} minimumScaleFactor={0.5}>
          {next.left === 0 ? '就是今天' : next.left}
        </Text>
        {next.left > 0 && <Text font="subheadline" color="secondary">天</Text>}
      </HStack>
    </VStack>
  )
  if (size.name === 'small') return <VStack background={BACKGROUND}>{main}</VStack>
  return (
    <HStack spacing={16} background={BACKGROUND}>
      {main}
      <VStack spacing={10} width="fill">
        {others.slice(0, 3).map((day) => (
          <HStack key={day.id} spacing={8}>
            <Text font="footnote" width="fill">{day.name}</Text>
            <Text font="footnote" weight="semibold" color={PINK}>{day.left} 天</Text>
          </HStack>
        ))}
      </VStack>
    </HStack>
  )
}
