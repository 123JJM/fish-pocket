import { VStack, HStack, Spacer, Text, Icon, Link } from 'fishpocket/widget';
import { t, unit } from '../i18n.js';
import { KEY, inOrder, offset, parse, read } from '../data.js';

/// Nothing saved yet: the page has not been opened, and may still have an earlier version's data to move over.
export async function load() {
  const saved = await fishpocket.storage.get(KEY);
  return saved == null ? null : read(saved);
}

const SOFT = '#FFFFFFCC';
const dateText = (event, now) => parse(event.date).toLocaleDateString(navigator.language, {
  month: 'short', day: 'numeric', ...parse(event.date).getFullYear() !== new Date(now).getFullYear() && { year: 'numeric' },
});

/// The nearest date, large, on its own colour.
function Next({ event, now }) {
  const days = offset(event);
  return (
    <VStack alignment="topLeading" spacing={2} width="fill" height="fill">
      <Text font="subheadline" weight="semibold" color="white">{event.title}</Text>
      <Text font="caption" color={SOFT}>{dateText(event, now)}</Text>
      <Spacer />
      {days === 0
        ? <Text font={36} weight="bold" color="white" minimumScaleFactor={0.5}>{t.todayShort}</Text>
        : (
          <HStack alignment="firstTextBaseline" spacing={4}>
            <Text font={52} weight="bold" color="white" minimumScaleFactor={0.5}>{Math.abs(days)}</Text>
            <Text font="footnote" weight="medium" color={SOFT} minimumScaleFactor={0.7}>{t.rel(Math.abs(days), days > 0)}</Text>
          </HStack>
        )}
    </VStack>
  );
}

export default function Widget({ data, now, size }) {
  const [next, ...others] = data ? inOrder(data) : [];
  if (!next) {
    return (
      <VStack spacing={6}>
        <Icon name="calendar" font="title" color="indigo" />
        <Text font="footnote" color="secondary" lineLimit={3} alignment="center">{data ? t.empty : t.openFirst}</Text>
      </VStack>
    );
  }
  if (size.name === 'small') {
    return (
      <Link to={`#/${encodeURIComponent(next.id)}`}>
        <VStack background={next.color}><Next event={next} now={now} /></VStack>
      </Link>
    );
  }
  // The ones on the same side of today: so many days is enough to say.
  const same = others.filter((event) => (offset(event) >= 0) === (offset(next) >= 0));
  return (
    <HStack spacing={16} background={next.color}>
      <Link to={`#/${encodeURIComponent(next.id)}`}><Next event={next} now={now} /></Link>
      <VStack spacing={4} width="fill">
        {same.slice(0, Math.floor((size.height + 4) / 34)).map((event) => {
          const days = offset(event);
          return (
            <Link key={event.id} to={`#/${encodeURIComponent(event.id)}`}>
              <HStack spacing={8} height={30}>
                <Text font="footnote" color="white" width="fill">{event.title}</Text>
                <Text font="footnote" weight="semibold" color="white">{days === 0 ? t.todayShort : `${Math.abs(days)} ${unit(Math.abs(days))}`}</Text>
              </HStack>
            </Link>
          );
        })}
      </VStack>
    </HStack>
  );
}
