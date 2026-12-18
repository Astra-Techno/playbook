import axios from 'axios'

/**
 * POST /blocked-slots. When bookings fall inside the closure the API answers 409 with them;
 * ask the owner, then cancel them (full refund, players are told) and close.
 * Returns false when the owner chose not to go ahead.
 */
export async function closeSlots(body) {
  try {
    await axios.post('/blocked-slots', body)
    return true
  } catch (err) {
    const data = err.response?.data
    if (err.response?.status !== 409 || !Array.isArray(data?.bookings)) throw err
    const lines = data.bookings.map((b) => `• ${b.player} · ${String(b.start_time).slice(0, 16)}${b.space_name ? ' · ' + b.space_name : ''}`)
    const ok = window.confirm(
      `${data.message}\n\n${lines.join('\n')}\n\nOK: cancel ${data.bookings.length === 1 ? 'it' : 'them'} with a full refund (players are told) and close.\nCancel: go back.`
    )
    if (!ok) return false
    for (const b of data.bookings) {
      await axios.delete(`/bookings/${b.id}`)
    }
    await axios.post('/blocked-slots', { ...body, bookings_ack: true })
    return true
  }
}
