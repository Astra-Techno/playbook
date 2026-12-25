// "Pick the time, then the court" for one venue and one day, from GET /courts/day-board.
// Same rules as the app's kocourt_flutter/lib/screens/court_details/day_board.dart.
// Pure: tested in frontend/tests.

const slotAt = (space, hour) => space.slots.find((s) => s.hour === hour) || null
/** May this player take the slot? `covers(peak)` says whether their membership opens it. */
const openTo = (slot, covers) => !slot.members || covers(slot.members)

/** Has this hour started already? */
export function hourGone(date, hour, now = new Date()) {
  const [y, m, d] = String(date).split('-').map(Number)
  return new Date(y, m - 1, d, hour).getTime() < now.getTime()
}

/**
 * One row per hour: state 'past' | 'free' | 'members' | 'full', how many courts are free,
 * the lowest price among them, and the places left when the venue is one shared space.
 */
export function hourRows(board, { date, now = new Date(), covers = () => false } = {}) {
  return (board?.hours || []).map((hour) => {
    const free = board.spaces.map((sp) => slotAt(sp, hour)).filter((s) => s?.free)
    const mine = free.filter((s) => openTo(s, covers))
    const state = hourGone(date, hour, now) ? 'past' : mine.length ? 'free' : free.length ? 'members' : 'full'
    return {
      hour,
      state,
      free: mine.length,
      from: mine.length ? Math.min(...mine.map((s) => Number(s.price))) : null,
      varies: new Set(mine.map((s) => Number(s.price))).size > 1,
      left: board.spaces.length === 1 && mine.length ? (mine[0].left ?? null) : null,
      members: state === 'members' ? free[0].members : null,
    }
  })
}

/** Every court for the chosen hours: its total, or the hours that stop it. */
export function courtsFor(board, hours, covers = () => false) {
  if (!hours.length) return []
  return (board?.spaces || []).map((sp) => {
    const slots = hours.map((h) => slotAt(sp, h))
    const taken = hours.filter((h, i) => !slots[i]?.free)
    const locked = hours.filter((h, i) => slots[i]?.free && !openTo(slots[i], covers))
    const lefts = slots.map((s) => s?.left).filter((n) => n != null)
    return {
      id: sp.id,
      name: sp.name,
      free: !taken.length && !locked.length,
      taken,
      locked,
      total: slots.reduce((sum, s) => sum + Number(s?.price || 0), 0),
      left: lefts.length ? Math.min(...lefts) : null,
    }
  })
}

/**
 * The court to have ticked for these hours: the one already chosen while it is free,
 * or the only one that is. With several free, the player picks (null).
 */
export function courtToTick(courts, chosenId = undefined) {
  const free = courts.filter((c) => c.free)
  if (chosenId !== undefined && free.some((c) => String(c.id) === String(chosenId))) {
    return free.find((c) => String(c.id) === String(chosenId))
  }
  return free.length === 1 ? free[0] : null
}

/** The next hour after `hour` with a free court, or null. */
export const nextFree = (rows, hour) => rows.find((r) => r.hour > hour && r.state === 'free')?.hour ?? null

/** [[18, 19], [21]] from [18, 19, 21]: back-to-back hours become one booking. */
export function runs(hours) {
  const out = []
  for (const h of [...hours].sort((a, b) => a - b)) {
    const last = out[out.length - 1]
    if (last && h === last[last.length - 1] + 1) last.push(h)
    else out.push([h])
  }
  return out
}

/** Start and end of a run on `date`; the hour before midnight ends on the next day. */
export function runWindow(date, run) {
  const pad = (n) => String(n).padStart(2, '0')
  const end = run[run.length - 1] + 1
  if (end < 24) return { start_time: `${date} ${pad(run[0])}:00:00`, end_time: `${date} ${pad(end)}:00:00` }
  const [y, m, d] = date.split('-').map(Number)
  const next = new Date(y, m - 1, d + 1)
  return {
    start_time: `${date} ${pad(run[0])}:00:00`,
    end_time: `${next.getFullYear()}-${pad(next.getMonth() + 1)}-${pad(next.getDate())} 00:00:00`,
  }
}
