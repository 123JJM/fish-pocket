import { VStack, HStack, Spacer, Divider, Text, Icon } from 'fishpocket/widget'

const URL = 'https://open.er-api.com/v6/latest/USD'

// The network first; what was saved last time when there is none.
export async function load({ now }) {
  const last = await fishpocket.storage.get('last')
  try {
    const response = await fetch(URL)
    if (!response.ok) throw new Error(`HTTP ${response.status}`)
    const { rates } = await response.json()
    const fresh = {
      at: now,
      previous: last?.rates.CNY ?? rates.CNY,
      rates: { CNY: rates.CNY, JPY: rates.JPY, EUR: rates.EUR, HKD: rates.HKD },
    }
    await fishpocket.storage.set('last', fresh)
    return fresh
  } catch (error) {
    console.error(error)
    if (last) return last
    throw error
  }
}

const NAMES = { JPY: '100 日元', EUR: '1 欧元', HKD: '1 港币' }

export default function Widget({ data, now, size }) {
  const { CNY } = data.rates
  const change = CNY - data.previous
  const up = change >= 0
  const color = up ? { light: '#D70015', dark: '#FF6961' } : { light: '#248A3D', dark: '#30DB5B' }
  const at = new Date(data.at).toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit' })

  const main = (
    <VStack alignment="topLeading" spacing={4} width="fill" height="fill">
      <Text font="footnote" weight="medium" color="secondary">1 美元 =</Text>
      <Text font={36} weight="bold" minimumScaleFactor={0.6}>{CNY.toFixed(4)}</Text>
      <HStack spacing={4}>
        <Icon name={up ? 'arrow.up.right' : 'arrow.down.right'} font="footnote" weight="semibold" color={color} />
        <Text font="footnote" weight="semibold" color={color}>{Math.abs(change).toFixed(4)}</Text>
      </HStack>
      <Spacer />
      <Text font="caption2" color="secondary">{now - data.at > 24 * 3600 * 1000 ? '一天前的数据' : `${at} 更新`}</Text>
    </VStack>
  )
  if (size.name === 'small') return main
  return (
    <HStack spacing={16}>
      {main}
      <Divider />
      <VStack spacing={12} width="fill">
        {Object.keys(NAMES).map((code) => (
          <HStack key={code}>
            <Text font="footnote" color="secondary">{NAMES[code]}</Text>
            <Spacer />
            <Text font="footnote" weight="semibold">{((code === 'JPY' ? 100 : 1) * CNY / data.rates[code]).toFixed(3)}</Text>
          </HStack>
        ))}
      </VStack>
    </HStack>
  )
}
