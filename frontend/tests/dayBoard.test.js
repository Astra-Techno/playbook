import test from 'node:test'
import assert from 'node:assert/strict'
import { hourRows, courtsFor, courtToTick, nextFree, runs, runWindow } from '../src/utils/dayBoard.js'

const slot = (hour, free, price = 500, extra = {}) => ({ hour, free, price, members: null, left: null, ...extra })
const board = {
  hours: [17, 18, 19, 20],
  spaces: [
    { id: 1, name: 'Court A', slots: [slot(17, true), slot(18, false), slot(19, false), slot(20, true)] },
    { id: 2, name: 'Court B', slots: [slot(17, true, 700), slot(18, true, 700), slot(19, false, 700), slot(20, true, 700, { members: 'evening' })] },
  ],
}
const at = { date: '2026-12-26', now: new Date(2026, 11, 26, 17, 5) }

test('each hour says how many courts are free and from what price', () => {
  const rows = hourRows(board, { ...at, now: new Date(2026, 11, 26, 9) })
  assert.deepEqual(rows.map((r) => [r.hour, r.state, r.free, r.from]), [[17, 'free', 2, 500], [18, 'free', 1, 700], [19, 'full', 0, null], [20, 'free', 1, 500]])
  assert.equal(rows[0].varies, true)
  assert.equal(rows[1].varies, false)
})

test('an hour that has started is past', () => {
  assert.equal(hourRows(board, at)[0].state, 'past')
  assert.equal(hourRows(board, at)[1].state, 'free')
})

test('member hours open only with the right membership', () => {
  const only = { hours: [20], spaces: [board.spaces[1]] }
  assert.equal(hourRows(only, at)[0].state, 'members')
  assert.equal(hourRows(only, at)[0].members, 'evening')
  assert.equal(hourRows(only, { ...at, covers: (peak) => peak === 'evening' })[0].state, 'free')
  assert.deepEqual(courtsFor(only, [20])[0].locked, [20])
})

test('courts for the chosen hours: the total, or what stops them', () => {
  const [a, b] = courtsFor(board, [17, 18])
  assert.deepEqual([a.free, a.taken], [false, [18]])
  assert.deepEqual([b.free, b.total], [true, 1400])
  assert.deepEqual(courtsFor(board, []), [])
})

test('the only free court is ticked; with several the player picks; a picked one stays', () => {
  assert.equal(courtToTick(courtsFor(board, [18])).id, 2)
  assert.equal(courtToTick(courtsFor(board, [17])), null)
  assert.equal(courtToTick(courtsFor(board, [17]), 1).id, 1)
  assert.equal(courtToTick(courtsFor(board, [18]), 1).id, 2) // A went at 6 PM, B is the one left
  assert.equal(courtToTick(courtsFor(board, [19])), null)
})

test('a full hour offers the next free one', () => {
  const rows = hourRows(board, at)
  assert.equal(nextFree(rows, 19), 20)
  assert.equal(nextFree(rows, 20), null)
})

test('places left show for a single shared space', () => {
  const pool = { hours: [18], spaces: [{ id: 3, name: 'Pool', slots: [slot(18, true, 80, { left: 4 })] }] }
  assert.equal(hourRows(pool, at)[0].left, 4)
  assert.equal(hourRows(board, at)[1].left, null)
})

test('back-to-back hours are one booking, up to midnight', () => {
  assert.deepEqual(runs([19, 17, 18, 21]), [[17, 18, 19], [21]])
  assert.deepEqual(runWindow('2026-12-26', [17, 18]), { start_time: '2026-12-26 17:00:00', end_time: '2026-12-26 19:00:00' })
  assert.deepEqual(runWindow('2026-12-31', [23]), { start_time: '2026-12-31 23:00:00', end_time: '2027-01-01 00:00:00' })
})
