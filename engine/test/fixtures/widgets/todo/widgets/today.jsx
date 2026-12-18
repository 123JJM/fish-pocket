import { VStack, HStack, Spacer, Text, Icon, Button, Link } from 'fishpocket/widget'

export async function load() {
  return { todos: (await fishpocket.storage.get('todos')) ?? [] }
}

export const actions = {
  async setDone({ args }) {
    const todos = (await fishpocket.storage.get('todos')) ?? []
    await fishpocket.storage.set('todos', todos.map((t) => (t.id === args.id ? { ...t, done: args.done } : t)))
  },
}

function Row({ todo }) {
  return (
    <HStack spacing={6} width="fill">
      <Button action="setDone" args={{ id: todo.id, done: !todo.done }}>
        <Icon name={todo.done ? 'checkmark.circle.fill' : 'circle'} font="title3" color={todo.done ? 'orange' : 'tertiary'} width={28} height={28} />
      </Button>
      <Link to={`#/todo/${todo.id}`}>
        <Text font="subheadline" color={todo.done ? 'secondary' : 'primary'} width="fill">{todo.text}</Text>
      </Link>
      {todo.due && !todo.done && <Text font="caption" color="secondary">{todo.due}</Text>}
    </HStack>
  )
}

export default function Widget({ data, size }) {
  const open = data.todos.filter((t) => !t.done)
  const done = data.todos.filter((t) => t.done)
  // A header of 16, then rows of 28 with 4 above each.
  const room = Math.floor((size.height - 16) / 32)
  const shown = [...open, ...done].slice(0, room)

  if (size.name === 'small') {
    return (
      <VStack alignment="topLeading" spacing={0}>
        <Text font={44} weight="bold" color="orange">{open.length}</Text>
        <Text font="footnote" color="secondary">件没做完</Text>
        <Spacer />
        {open.slice(0, 2).map((t) => (
          <Text key={t.id} font="footnote" weight="medium">{t.text}</Text>
        ))}
      </VStack>
    )
  }
  return (
    <VStack alignment="topLeading" spacing={4}>
      <HStack>
        <Text font="footnote" weight="semibold" color="orange">今天</Text>
        <Spacer />
        <Text font="footnote" color="secondary">{`${done.length}/${data.todos.length}`}</Text>
      </HStack>
      {data.todos.length === 0 && <Text font="subheadline" color="secondary">没有待办</Text>}
      {shown.map((t) => <Row key={t.id} todo={t} />)}
    </VStack>
  )
}
