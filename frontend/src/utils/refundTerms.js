// Refund terms at checkout as clock times: "Cancel before 6 AM today: full refund".
// The policy comes with the payment quote. Pure: tested in frontend/tests.

const HOUR = 3600000
const num = (v) => Number(v) || 0

/**
 * [{ key, values }] lines; `key` is the English text with {0} places, so the page can show
 * it in the player's language. `when(date)` writes a moment ("6 AM today").
 * Several games (weekly) have no single clock time, so those say hours before each game.
 */
export function refundLines(policy, { starts = [], now = new Date(), when = String, membership = false, feePaise = 0 } = {}) {
  const lines = []
  const add = (key, ...values) => lines.push({ key, values })
  if (membership) {
    add('Membership cancellations are reviewed by support')
  } else if (!policy['cancellation.enabled']) {
    add('This venue does not allow cancellations by players')
  } else {
    const full = num(policy['cancellation.full_hours'])
    const partial = num(policy['cancellation.partial_hours'])
    const percent = num(policy['cancellation.partial_percent'])
    const late = num(policy['cancellation.late_percent'])
    const hasPartial = percent > 0 && partial < full
    if (starts.length === 1) {
      const start = starts[0]
      const cut = (hours) => new Date(start.getTime() - hours * HOUR)
      const openFull = cut(full) > now
      const openPartial = hasPartial && cut(partial) > now
      if (openFull) add('Cancel before {0}: full refund', when(cut(full)))
      if (openPartial) add('Cancel before {0}: {1}% refund', when(cut(partial)), percent)
      if (openFull || openPartial) late > 0 ? add('After that: {0}% refund', late) : add('After that: no refund')
      else late > 0 ? add('If you cancel, you get {0}% back', late) : add('No refund if you cancel: the game is too close')
    } else {
      add('Full refund up to {0} hours before each game', full)
      if (hasPartial) add('{0}% refund up to {1} hours before', percent, partial)
      late > 0 ? add('After that: {0}% refund', late) : add('After that: no refund')
    }
    if (feePaise > 0 && policy['cancellation.fee_refund'] === 'never') add('The KoCourt fee is not refunded when you cancel')
    else if (feePaise > 0 && policy['cancellation.fee_refund'] === 'full_refund_only') add('The KoCourt fee comes back only with a full refund')
  }
  add('If the venue cancels, you get the full amount back')
  if (num(policy['refund.expected_days']) > 0) add('Refunds reach your payment method in about {0} working days', policy['refund.expected_days'])
  return lines
}
