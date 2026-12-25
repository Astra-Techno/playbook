import test from 'node:test'
import assert from 'node:assert/strict'
import { refundLines } from '../src/utils/refundTerms.js'

const policy = {
  'cancellation.enabled': true, 'cancellation.full_hours': 12, 'cancellation.partial_hours': 6,
  'cancellation.partial_percent': 50, 'cancellation.late_percent': 0, 'cancellation.fee_refund': 'full_refund_only', 'refund.expected_days': 7,
}
const start = new Date(2026, 11, 26, 18)
const clock = (d) => `${d.getDate()} ${d.getHours()}h`
const lines = (p, now, extra = {}) => refundLines(p, { starts: [start], now, when: clock, ...extra })
  .map(({ key, values }) => key.replace(/\{(\d)\}/g, (_, i) => values[i]))
const ends = ['If the venue cancels, you get the full amount back', 'Refunds reach your payment method in about 7 working days']

test('well before the game: both deadlines as clock times', () => {
  assert.deepEqual(lines(policy, new Date(2026, 11, 25, 9)),
    ['Cancel before 26 6h: full refund', 'Cancel before 26 12h: 50% refund', 'After that: no refund', ...ends])
})

test('a deadline that has gone is not offered', () => {
  assert.deepEqual(lines(policy, new Date(2026, 11, 26, 8)).slice(0, 2), ['Cancel before 26 12h: 50% refund', 'After that: no refund'])
  assert.equal(lines(policy, new Date(2026, 11, 26, 15))[0], 'No refund if you cancel: the game is too close')
  assert.equal(lines({ ...policy, 'cancellation.late_percent': 20 }, new Date(2026, 11, 26, 15))[0], 'If you cancel, you get 20% back')
})

test('no half-way step when the venue has none', () => {
  assert.deepEqual(lines({ ...policy, 'cancellation.partial_percent': 0 }, new Date(2026, 11, 25, 9)).slice(0, 2), ['Cancel before 26 6h: full refund', 'After that: no refund'])
})

test('weekly games say hours before each game', () => {
  assert.equal(refundLines(policy, { starts: [start, start] })[0].key, 'Full refund up to {0} hours before each game')
})

test('no cancelling, memberships and the KoCourt fee are said plainly', () => {
  assert.equal(lines({ ...policy, 'cancellation.enabled': false }, new Date())[0], 'This venue does not allow cancellations by players')
  assert.equal(lines(policy, new Date(), { membership: true })[0], 'Membership cancellations are reviewed by support')
  const early = new Date(2026, 11, 25, 9)
  assert.ok(lines(policy, early, { feePaise: 1000 }).includes('The KoCourt fee comes back only with a full refund'))
  assert.ok(lines({ ...policy, 'cancellation.fee_refund': 'never' }, early, { feePaise: 1000 }).includes('The KoCourt fee is not refunded when you cancel'))
  assert.ok(!lines(policy, early).some((l) => l.includes('KoCourt fee')))
})
