import { VStack, HStack, ZStack, Spacer, Text, Icon, ProgressView, Rectangle, Button } from 'fishpocket/widget';
import { locale, t } from '../i18n.js';
import { KEY, countOn, dayShare, doneOn, isDue, iso, parse, read, shift, streakOf, todayKey } from '../data.js';

const GREEN = { light: '#1E9E60', dark: '#3CCF85' };
const PAPER = { light: '#FFFFFF', dark: '#1A1C1B' };

/// Nothing saved yet, the page never opened: the habits it starts with, which can be ticked off here too.
export async function load() {
  return read(await fishpocket.storage.get(KEY));
}

export const actions = {
  /// What the count should be, not "one more": the picture tapped may be an old one.
  async count({ args }) {
    const data = read(await fishpocket.storage.get(KEY));
    const day = { ...data.log[args.day], [args.id]: args.count };
    if (!args.count) delete day[args.id];
    await fishpocket.storage.set(KEY, { ...data, log: { ...data.log, [args.day]: day } });
  },
};

/// A ring that fills with each time, then a tick. A tap adds one; on a tick, it starts over.
function Check({ habit, count, day }) {
  const done = count >= habit.target;
  return (
    <Button action="count" args={{ day, id: habit.id, count: done ? 0 : count + 1 }}>
      <ZStack width={30} height={30}>
        {done
          ? <Icon name="checkmark.circle.fill" font={24} color={habit.color} />
          : <ProgressView style="circular" value={count} total={habit.target} color={habit.color} width={22} lineWidth={3} />}
      </ZStack>
    </Button>
  );
}

function Row({ habit, log, day, wide }) {
  const count = countOn(log, day, habit.id);
  const run = wide ? streakOf(habit, log, day) : 0;
  return (
    <HStack spacing={6} height={30}>
      <Text font={15}>{habit.emoji}</Text>
      <Text font="subheadline" color={count >= habit.target ? 'secondary' : 'primary'} width="fill">{habit.name}</Text>
      {run > 1 && <Text font="caption" color="secondary">{t.streak(run)}</Text>}
      <Check habit={habit} count={count} day={day} />
    </HStack>
  );
}

function Ring({ done, all, width }) {
  return (
    <ZStack>
      <ProgressView style="circular" value={done} total={all || 1} color={GREEN} lineWidth={width / 9} width={width} />
      <Text font={Math.round(width / 4.2)} weight="bold">{`${done}/${all}`}</Text>
    </ZStack>
  );
}

/// How the last seven days went, today at the end.
function Week({ data, today }) {
  const letter = new Intl.DateTimeFormat(locale, { weekday: 'narrow' });
  return (
    <HStack spacing={0}>
      {[6, 5, 4, 3, 2, 1, 0].map((back) => shift(today, -back)).map((day) => (
        <VStack key={day} spacing={3} width="fill">
          <Text font={11} weight={day === today ? 'bold' : 'regular'} color={day === today ? 'primary' : 'secondary'}>{letter.format(parse(day))}</Text>
          <ProgressView style="circular" value={dayShare(data, day) ?? 0} color={GREEN} width={22} lineWidth={3} />
        </VStack>
      ))}
    </HStack>
  );
}

/// This month as a calendar, each day a ring of how much of it got done, as large as `height` allows.
function Month({ data, today, width, height }) {
  const [year, month] = today.split('-').map(Number);
  // The week starts on Monday in Chinese and Spanish, on Sunday in the others.
  const monday = /^(zh-Hans|zh-CN|zh-SG|es)/.test(locale);
  const before = (new Date(year, month - 1, 1).getDay() + (monday ? 6 : 0)) % 7;
  const days = Array.from({ length: new Date(year, month, 0).getDate() }, (_, index) => iso(new Date(year, month - 1, index + 1)));
  const cells = [...Array(before).fill(null), ...days];
  while (cells.length % 7) cells.push(null);
  const weeks = cells.length / 7;
  const ring = Math.max(22, Math.min(38, Math.floor(width / 7) - 6, Math.floor((height - 18) / weeks) - 5));
  const letter = new Intl.DateTimeFormat(locale, { weekday: 'narrow' });
  // 1 June 2026 is a Monday.
  const letters = Array.from({ length: 7 }, (_, index) => letter.format(new Date(2026, 5, (monday ? 1 : 7) + index)));
  return (
    <VStack spacing={5}>
      <HStack spacing={0}>
        {letters.map((text, index) => <Text key={index} font={11} color="secondary" width="fill" alignment="center">{text}</Text>)}
      </HStack>
      {Array.from({ length: weeks }, (_, week) => (
        <HStack key={week} spacing={0}>
          {cells.slice(week * 7, week * 7 + 7).map((day, index) => (day
            ? (
              <ZStack key={day} width="fill" height={ring}>
                {day <= today && <ProgressView style="circular" value={dayShare(data, day) ?? 0} color={GREEN} width={ring} lineWidth={ring / 9} />}
                <Text font={Math.round(ring * 0.4)} weight={day === today ? 'bold' : 'regular'} color={day === today ? 'primary' : day < today ? 'secondary' : 'tertiary'}>{Number(day.slice(8))}</Text>
              </ZStack>
            )
            : <Rectangle key={index} color="clear" height={ring} />))}
        </HStack>
      ))}
    </VStack>
  );
}

export default function Widget({ data, size }) {
  const day = todayKey();
  const due = data.habits.filter((habit) => isDue(habit, day));
  const done = due.filter((habit) => doneOn(habit, data.log, day));
  // What is left to do first; done ones stay below, where a slip can be taken back.
  const rows = [...due.filter((habit) => !done.includes(habit)), ...done];
  const left = due.length - done.length;
  const title = !due.length ? t.nothingDue : left ? t.left(left) : t.allDone;

  if (size.name === 'medium') {
    return (
      <HStack spacing={18} background={PAPER}>
        <VStack spacing={6} width={92}>
          <Ring done={done.length} all={due.length} width={Math.min(84, size.height - 22)} />
          <Text font="caption" weight="medium" color="secondary" minimumScaleFactor={0.7}>{title}</Text>
        </VStack>
        <VStack spacing={4} width="fill">
          {rows.slice(0, Math.floor((size.height + 4) / 34)).map((habit) => <Row key={habit.id} habit={habit} log={data.log} day={day} />)}
        </VStack>
      </HStack>
    );
  }
  const head = (
    <HStack spacing={14}>
      <Ring done={done.length} all={due.length} width={58} />
      <VStack alignment="leading" spacing={2} width="fill">
        <Text font="headline">{title}</Text>
        <Text font="footnote" color="secondary">{parse(day).toLocaleDateString(locale, { month: 'long', day: 'numeric', weekday: 'long' })}</Text>
      </VStack>
    </HStack>
  );
  const list = (count) => (
    <VStack spacing={4}>
      {rows.slice(0, count).map((habit) => <Row key={habit.id} habit={habit} log={data.log} day={day} wide />)}
    </VStack>
  );
  if (size.name === 'large') {
    return (
      <VStack alignment="topLeading" spacing={12} background={PAPER}>
        {head}
        <Week data={data} today={day} />
        {list(Math.floor((size.height - 58 - 38 - 24 + 4) / 34))}
      </VStack>
    );
  }
  if (size.name === 'extraLarge') {
    // The month takes what the habits leave, and six weeks of it always fit.
    const count = Math.min(rows.length, 6, Math.floor((size.height - 58 - 48 - 175 + 4) / 34));
    return (
      <VStack alignment="topLeading" spacing={12} background={PAPER}>
        {head}
        <Spacer />
        <Month data={data} today={day} width={size.width} height={size.height - 58 - 48 - count * 34 + 4} />
        <Spacer />
        {list(count)}
      </VStack>
    );
  }
  return (
    <VStack alignment="topLeading" spacing={4} background={PAPER}>
      <HStack>
        <Text font={13} weight="semibold" color={GREEN} minimumScaleFactor={0.7}>{title}</Text>
        <Spacer />
        <Text font={13} color="secondary">{`${done.length}/${due.length}`}</Text>
      </HStack>
      {rows.slice(0, Math.floor((size.height - 16) / 34)).map((habit) => <Row key={habit.id} habit={habit} log={data.log} day={day} />)}
    </VStack>
  );
}
