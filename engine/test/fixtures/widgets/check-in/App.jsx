import { useEffect, useState } from 'react'
import { dayKey, streak } from './streak.js'

export default function App() {
  const [log, setLog] = useState({})
  useEffect(() => {
    fishpocket.storage.get('log').then((saved) => setLog(saved ?? {}))
    return fishpocket.storage.onChange(({ key, value }) => key === 'log' && setLog(value ?? {}))
  }, [])
  const check = () => {
    const next = { ...log, [dayKey()]: true }
    setLog(next)
    fishpocket.storage.set('log', next)
  }
  return (
    <main style={{ padding: 24, fontFamily: '-apple-system' }}>
      <h1>连续 {streak(log)} 天</h1>
      <button onClick={check} disabled={log[dayKey()]}>{log[dayKey()] ? '今天打过了' : '打卡'}</button>
    </main>
  )
}
