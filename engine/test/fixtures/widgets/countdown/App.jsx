import { useEffect, useState } from 'react'
import { coming } from './days.js'

export default function App() {
  const [days, setDays] = useState([])
  useEffect(() => {
    fishpocket.storage.get('days').then((saved) => setDays(saved ?? []))
  }, [])
  return (
    <ul style={{ padding: 24, fontFamily: '-apple-system' }}>
      {coming(days, Date.now()).map((day) => <li key={day.id}>{day.name}：{day.left} 天</li>)}
    </ul>
  )
}
