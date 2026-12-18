import { VStack, HStack, Spacer, Text, Icon, Link } from 'fishpocket/widget'

// The agent writes `digest` each morning; the widget only shows it.
export async function load() {
  return await fishpocket.storage.get('digest')
}

function age(at, now) {
  const hours = Math.floor((now - Date.parse(at)) / 3600000)
  if (hours < 1) return '刚刚整理'
  if (hours < 24) return `${hours} 小时前整理`
  return `${Math.floor(hours / 24)} 天前整理`
}

// "3 小时前" goes on by itself for the rest of the day.
export function redrawAt({ data, now }) {
  if (!data) return []
  const first = Date.parse(data.at)
  return Array.from({ length: 24 }, (_, i) => first + (i + 1) * 3600000).filter((t) => t > now)
}

export default function Widget({ data, now, size }) {
  if (!data || data.items.length === 0) {
    return (
      <VStack spacing={6}>
        <Icon name="newspaper" font="title2" color="secondary" />
        <Text font="subheadline" color="secondary">早报还没来</Text>
      </VStack>
    )
  }
  const large = size.name === 'large'
  return (
    <VStack alignment="topLeading" spacing={large ? 12 : 8}>
      <HStack spacing={6}>
        <Icon name="newspaper.fill" font="footnote" color="red" />
        <Text font="footnote" weight="semibold" color="red">早报</Text>
        <Spacer />
        <Text font="caption2" color="secondary">{age(data.at, now)}</Text>
      </HStack>
      <VStack spacing={0} height="fill">
        {data.items.slice(0, large ? 4 : 2).map((item, i) => [
          i > 0 && <Spacer key={`gap-${i}`} />,
          <Link key={i} to={item.url}>
            <VStack alignment="leading" spacing={2} width="fill">
              <Text font="subheadline" weight="semibold" lineLimit={large && i === 0 ? 2 : 1}>{item.title}</Text>
              <Text font="caption" color="secondary" lineLimit={large ? 2 : 1}>{large ? item.summary : `${item.source} · ${item.summary}`}</Text>
            </VStack>
          </Link>,
        ])}
      </VStack>
    </VStack>
  )
}
