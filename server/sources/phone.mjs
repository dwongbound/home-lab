// What the iPhone reports about itself for Jarvis (Dylan 2026-12-21: "Do
// 2, 3, and 4"): Focus and battery (POST /api/jarvis/device) and a week of
// Health numbers and workouts (POST /api/jarvis/health/daily). Checked
// here, then passed to Jarvis /device and /health/daily. Health values
// are never logged.

/** The most days and workouts one Health send carries. */
export const MAX_HEALTH_DAYS = 31
export const MAX_WORKOUTS = 200

const DATE = /^\d{4}-\d{2}-\d{2}$/
const WORKOUT_TYPE = /^[a-z][a-z ]{0,29}$/
const WORKOUT_ID = /^[A-Za-z0-9-]{1,64}$/

/** A finite number in [min, max], or null. */
function inRange(value, min, max) {
  if (typeof value !== 'number' || !Number.isFinite(value)) return null
  if (value < min || value > max) return null
  return value
}

/** A time string that parses, or null. */
function timeOrNull(value) {
  if (typeof value !== 'string' || value.length > 40) return null
  return Number.isNaN(Date.parse(value)) ? null : value
}

/** Copies each number field that is in range; a wrong one makes the whole thing null. */
function numbers(raw, fields) {
  const out = {}
  for (const [key, min, max] of fields) {
    if (raw[key] === undefined) continue
    const value = inRange(raw[key], min, max)
    if (value === null) return null
    out[key] = value
  }
  return out
}

/** Focus `{on, name?, at?}`, or null. */
function parseFocus(raw) {
  if (raw === null || typeof raw !== 'object' || typeof raw.on !== 'boolean') return null
  const focus = { on: raw.on }
  if (typeof raw.name === 'string' && raw.name.trim() && raw.name.length <= 40) focus.name = raw.name.trim()
  const at = timeOrNull(raw.at)
  if (at !== null) focus.at = at
  return focus
}

/** Battery `{level 0-100, charging, at?}`, or null. */
function parseBattery(raw) {
  if (raw === null || typeof raw !== 'object' || typeof raw.charging !== 'boolean') return null
  const level = inRange(raw.level, 0, 100)
  if (level === null) return null
  const battery = { level, charging: raw.charging }
  const at = timeOrNull(raw.at)
  if (at !== null) battery.at = at
  return battery
}

/** `{focus?, battery?}` with at least one, or null for anything else. */
export function parseDeviceReport(body) {
  if (body === null || typeof body !== 'object') return null
  const out = {}
  if (body.focus !== undefined) {
    const focus = parseFocus(body.focus)
    if (focus === null) return null
    out.focus = focus
  }
  if (body.battery !== undefined) {
    const battery = parseBattery(body.battery)
    if (battery === null) return null
    out.battery = battery
  }
  return out.focus || out.battery ? out : null
}

/** One stats day `{date, steps?, active_kcal?, resting_hr?, hrv_ms?, weight_kg?}`, or null. */
function parseHealthDay(raw) {
  if (raw === null || typeof raw !== 'object' || typeof raw.date !== 'string' || !DATE.test(raw.date)) return null
  const values = numbers(raw, [
    ['steps', 0, 200000],
    ['active_kcal', 0, 20000],
    ['resting_hr', 20, 250],
    ['hrv_ms', 0, 1000],
    ['weight_kg', 20, 400],
  ])
  return values === null ? null : { date: raw.date, ...values }
}

/** One workout `{id, type, start, end, minutes, kcal?, distance_m?}`, or null. */
function parseWorkout(raw) {
  if (raw === null || typeof raw !== 'object') return null
  if (typeof raw.id !== 'string' || !WORKOUT_ID.test(raw.id)) return null
  if (typeof raw.type !== 'string' || !WORKOUT_TYPE.test(raw.type)) return null
  const start = timeOrNull(raw.start)
  const end = timeOrNull(raw.end)
  const minutes = inRange(raw.minutes, 0, 2000)
  if (start === null || end === null || minutes === null) return null
  const values = numbers(raw, [
    ['kcal', 0, 20000],
    ['distance_m', 0, 1000000],
  ])
  return values === null ? null : { id: raw.id, type: raw.type, start, end, minutes, ...values }
}

/** `{days, workouts}` with something in it, or null (one bad entry spoils the send). */
export function parseHealthDaily(body) {
  if (body === null || typeof body !== 'object') return null
  const rawDays = body.days ?? []
  const rawWorkouts = body.workouts ?? []
  if (!Array.isArray(rawDays) || rawDays.length > MAX_HEALTH_DAYS) return null
  if (!Array.isArray(rawWorkouts) || rawWorkouts.length > MAX_WORKOUTS) return null
  const days = []
  for (const raw of rawDays) {
    const day = parseHealthDay(raw)
    if (day === null) return null
    days.push(day)
  }
  const workouts = []
  for (const raw of rawWorkouts) {
    const workout = parseWorkout(raw)
    if (workout === null) return null
    workouts.push(workout)
  }
  if (days.length === 0 && workouts.length === 0) return null
  return { days, workouts }
}
