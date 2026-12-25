import test from 'node:test'
import assert from 'node:assert/strict'
import { safeNext, loginRoute, backFromLogin, pickQuery, pickFromQuery } from '../src/utils/returnPath.js'

test('only a page of this site is a place to go after signing in', () => {
  assert.equal(safeNext('/courts/2?date=2026-12-26&hours=18'), '/courts/2?date=2026-12-26&hours=18')
  assert.equal(safeNext(['/courts/2', 'x']), '/courts/2')
  for (const bad of ['https://evil.example', '//evil.example', '/\\evil.example', '/a\\b', '/\t/evil.example', 'courts/2', '', null, undefined, '/login', '/login?next=/login']) {
    assert.equal(safeNext(bad), null, String(bad))
  }
  assert.equal(safeNext('/login-help'), '/login-help')
})

test('the sign-in link carries the page, except Home', () => {
  assert.deepEqual(loginRoute('/bookings'), { path: '/login', query: { next: '/bookings' } })
  assert.deepEqual(loginRoute('/'), { path: '/login' })
  assert.deepEqual(loginRoute('//evil.example'), { path: '/login' })
})

test('turning back from sign-in keeps the choice but does not open payment', () => {
  assert.equal(backFromLogin('/courts/2?date=2026-12-26&hours=18%2C19&space=5&book=1'), '/courts/2?date=2026-12-26&hours=18%2C19&space=5')
  assert.equal(backFromLogin('/courts/2?book=1'), '/courts/2')
  assert.equal(backFromLogin('/bookings'), '/') // needs sign-in: going back there would loop
  assert.equal(backFromLogin(undefined), '/')
})

test('a choice survives the trip through a link', () => {
  const pick = { date: '2026-12-26', hours: [18, 19], space: 5, squad: [7, 9], repeat: [6], until: '2027-01-31' }
  assert.deepEqual(pickFromQuery({ ...pickQuery(pick), book: '1' }), { ...pick, book: true })
})

test('links from Home and from a rebook name their hours differently', () => {
  assert.deepEqual(pickFromQuery({ date: '2026-12-26', hour: '18' }).hours, [18])
  assert.deepEqual(pickFromQuery({ date: '2026-12-26', start: '22', end: '24' }).hours, [22, 23])
  assert.deepEqual(pickFromQuery({ date: '2026-12-26' }).hours, [])
  assert.equal(pickFromQuery({ date: '2026-12-26', start: '18', end: '19' }).book, false)
})

test('a broken link is no choice', () => {
  assert.equal(pickFromQuery({}), null)
  assert.equal(pickFromQuery({ date: '2026-13-45', hour: '18' }), null)
  assert.deepEqual(pickFromQuery({ date: '2026-12-26', hours: '99,x,18,18,-3', space: 'x', repeat: '1', until: 'soon' }),
    { date: '2026-12-26', hours: [18], space: null, squad: [], repeat: [], until: '', book: false })
})
