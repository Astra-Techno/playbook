// Small additions to utils/format.js for the business pages: "09:00" as "9 AM", weekday names.
import { clock } from './format'
import { t } from '../i18n'

const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']

/** "09:00" as "9 AM". */
export const hhmm = (s) => (s ? clock(`2000-01-01 ${s}`) : '')

/** A weekday number (0 Sunday … 6 Saturday, 7 Sunday too) as its short name, in the chosen language. */
export const weekday = (n) => t(DAYS[((Number(n) % 7) + 7) % 7])
