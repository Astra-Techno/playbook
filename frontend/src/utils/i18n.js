// English and Tamil for the player side. The Tamil lines live in one file shared with the
// app, keyed by the English text; a line without a translation stays English.
import { ref, computed } from 'vue'
import tamil from '../../../kocourt_shared/assets/i18n/player_ta.json'
import { clock, friendlyDay } from './format'

const KEY = 'kocourt_language'
const phrases = Object.assign({}, ...Object.values(tamil.lines))

const read = () => { try { return localStorage.getItem(KEY) } catch { return null } }
const saved = ref(read())

/** 'en' or 'ta'. */
export const lang = computed(() => (saved.value === 'ta' ? 'ta' : 'en'))
/** False until the player has picked a language, so the first visit can ask. */
export const languageChosen = computed(() => saved.value === 'ta' || saved.value === 'en')

const mark = () => { document.documentElement.lang = lang.value }
mark()

export function chooseLanguage(code) {
  saved.value = code === 'ta' ? 'ta' : 'en'
  try { localStorage.setItem(KEY, saved.value) } catch { /* private window: keep for this visit */ }
  mark()
}

/** t('{0} courts free', 3): the line in the chosen language with its values filled in. */
export function t(text, ...values) {
  const line = (lang.value === 'ta' && phrases[text]) || text
  return line.replace(/\{(\d)\}/g, (_, i) => String(values[i] ?? ''))
}

/** "Today", "Tomorrow" or "Wed 26 Nov". */
export function dayText(value, now = new Date()) {
  const text = friendlyDay(value, now)
  if (lang.value !== 'ta' || !text) return text
  if (phrases[text]) return phrases[text]
  const [week, date, month, year] = text.split(' ')
  return [tamil.days[week], date, tamil.months[month], year].filter(Boolean).join(' ')
}

/** "6 AM today", "6 AM on Wed 26 Nov"; Tamil puts the day first. */
export function momentText(value, now = new Date()) {
  const day = friendlyDay(value, now)
  if (lang.value === 'ta') return `${dayText(value, now)} ${clock(value)}`
  return /^(Today|Tomorrow|Yesterday)$/.test(day) ? `${clock(value)} ${day.toLowerCase()}` : `${clock(value)} on ${day}`
}

/** Short weekday for the day chips. */
export function weekdayText(value) {
  const week = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][new Date(value).getDay()]
  return lang.value === 'ta' ? tamil.days_short[week] : week
}
