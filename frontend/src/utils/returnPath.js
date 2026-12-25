// Where to go after signing in. The page a guest was on is kept in ?next=, so a chosen
// court, day and time are still there afterwards. Pure: tested in frontend/tests.

/** Only a path on this site; anything else (another site, the sign-in page itself) is null. */
export function safeNext(value) {
  const path = Array.isArray(value) ? value[0] : value
  if (typeof path !== 'string' || !path.startsWith('/')) return null
  // "//site" and "/\site" are other hosts to a browser; it also drops tabs and new lines.
  // eslint-disable-next-line no-control-regex
  if (/^\/[/\\]/.test(path) || /[\u0000-\u001f\\]/.test(path)) return null
  if (/^\/login(?:[/?#]|$)/.test(path)) return null
  return path
}

/** Route for the sign-in page that comes back to `path`. */
export function loginRoute(path) {
  const next = safeNext(path)
  return next && next !== '/' ? { path: '/login', query: { next } } : { path: '/login' }
}

/** Leaving sign-in without signing in: back to the venue page as it was, else Home. */
export function backFromLogin(value) {
  const next = safeNext(value)
  if (!next || !next.startsWith('/courts/')) return '/'
  const [path, query = ''] = next.split('?')
  const params = new URLSearchParams(query)
  params.delete('book') // do not open payment for someone who turned back
  params.delete('join')
  return params.size ? `${path}?${params}` : path
}

/** The choice on a venue page as a query: { date, hours: '18,19', space, book: '1' }. */
export function pickQuery({ date, hours = [], space = null, squad = [], repeat = [], until = '' }) {
  return {
    date,
    hours: hours.join(','),
    ...(space ? { space: String(space) } : {}),
    ...(squad.length ? { squad: squad.join(',') } : {}),
    ...(repeat.length && until ? { repeat: repeat.join(','), until } : {}),
  }
}

const numbers = (value) => String(value ?? '').split(',').filter((v) => /^\d{1,9}$/.test(v)).map(Number)

/**
 * The choice carried in a venue link, or null when it names no valid day.
 * Understands ?hours=18,19, ?hour=18 (from Home) and ?start=18&end=20 (rebook links).
 */
export function pickFromQuery(query) {
  const isDay = (v) => /^\d{4}-\d{2}-\d{2}$/.test(String(v ?? '')) && !Number.isNaN(Date.parse(v))
  if (!isDay(query?.date)) return null
  let hours = numbers(query.hours ?? query.hour)
  const start = Number(query.start)
  const end = Number(query.end)
  if (!hours.length && query.start != null && start >= 0 && end > start && end <= 24) {
    hours = Array.from({ length: end - start }, (_, i) => start + i)
  }
  const until = isDay(query.until) ? String(query.until) : ''
  return {
    date: String(query.date),
    hours: [...new Set(hours.filter((h) => h < 24))].sort((a, b) => a - b),
    space: /^\d+$/.test(String(query.space ?? '')) ? Number(query.space) : null,
    squad: numbers(query.squad).filter((n) => n > 0),
    repeat: until ? numbers(query.repeat).filter((n) => n < 7) : [],
    until,
    book: String(query.book ?? '') === '1',
  }
}
