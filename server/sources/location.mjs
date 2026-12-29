// The iPhone's own location for Jarvis (Dylan 2026-12-20: "Can we start
// using the app for location tracking?"): fixes and arrive/leave events
// checked here, then passed to Jarvis POST /location. Coordinates are never
// logged. The places the phone watches come from Home Assistant's zones
// (`toPlace`), so no address is kept in this repo.

/** The most fixes one POST carries (Jarvis takes up to 500). */
export const MAX_FIXES = 500
/** The most arrive/leave events one POST carries (Jarvis takes up to 500). */
export const MAX_EVENTS = 500

const ACTIVITY = /^[a-z_]{1,20}$/
const PLACE = /^[a-z0-9 _-]{1,40}$/

/** A finite number in [min, max], or null. */
function inRange(value, min, max) {
  if (typeof value !== 'number' || !Number.isFinite(value)) return null
  if (value < min || value > max) return null
  return value
}

/** A time string that parses, or null (Jarvis then uses now). */
function timeOrNull(value) {
  if (typeof value !== 'string' || value.length > 40) return null
  return Number.isNaN(Date.parse(value)) ? null : value
}

/** One fix `{lat, lon, accuracy?, at?, speed?, activity?}`, or null when lat or lon is missing or wrong. */
export function parseFix(raw) {
  if (raw === null || typeof raw !== 'object') return null
  const lat = inRange(raw.lat, -90, 90)
  const lon = inRange(raw.lon, -180, 180)
  if (lat === null || lon === null) return null
  const fix = { lat, lon }
  const accuracy = inRange(raw.accuracy, 0, 100000)
  if (accuracy !== null) fix.accuracy = accuracy
  const at = timeOrNull(raw.at)
  if (at !== null) fix.at = at
  const speed = inRange(raw.speed, 0, 400)
  if (speed !== null) fix.speed = speed
  if (typeof raw.activity === 'string' && ACTIVITY.test(raw.activity)) fix.activity = raw.activity
  return fix
}

/** An arrive/leave event for one of his zones, or null. */
export function parseEvent(raw) {
  if (raw === null || typeof raw !== 'object') return null
  if (raw.type !== 'arrive' && raw.type !== 'leave') return null
  if (typeof raw.place !== 'string') return null
  const place = raw.place.trim().toLowerCase()
  if (!PLACE.test(place)) return null
  const event = { type: raw.type, place }
  const at = timeOrNull(raw.at)
  if (at !== null) event.at = at
  return event
}

/**
 * What the app sent, cleaned for Jarvis: `{fixes, event?, events?, stopped?}`
 * with at least one fix, event or stop, or null for anything else (a bad fix
 * or event spoils the batch, so the app hears about it instead of losing
 * points quietly). A single unwrapped fix is read as a batch of one.
 * `events` is a batch of arrive/leave; `stopped: {at?}` = he turned
 * Location off, so Jarvis goes back to Home Assistant.
 */
export function parseLocation(body) {
  if (body === null || typeof body !== 'object') return null
  let rawFixes = body.fixes
  if (rawFixes === undefined && body.lat !== undefined) rawFixes = [body]
  if (rawFixes === undefined) rawFixes = []
  if (!Array.isArray(rawFixes) || rawFixes.length > MAX_FIXES) return null
  const fixes = []
  for (const raw of rawFixes) {
    const fix = parseFix(raw)
    if (fix === null) return null
    fixes.push(fix)
  }
  const out = { fixes }
  if (body.event !== undefined) {
    const event = parseEvent(body.event)
    if (event === null) return null
    out.event = event
  }
  if (body.events !== undefined) {
    if (!Array.isArray(body.events) || body.events.length > MAX_EVENTS) return null
    const events = []
    for (const raw of body.events) {
      const event = parseEvent(raw)
      if (event === null) return null
      events.push(event)
    }
    if (events.length > 0) out.events = events
  }
  if (body.stopped !== undefined) {
    if (body.stopped === null || typeof body.stopped !== 'object') return null
    const at = timeOrNull(body.stopped.at)
    out.stopped = at === null ? {} : { at }
  }
  if (fixes.length === 0 && out.event === undefined && out.events === undefined && out.stopped === undefined) return null
  return out
}

/**
 * A Home Assistant zone (`zone.home`) as a place the phone watches:
 * `{name, lat, lon, radius}` with the name from the entity id, the same
 * lowercase name his playbooks use. Null for anything else.
 */
export function toPlace(entity) {
  if (typeof entity?.entity_id !== 'string' || !entity.entity_id.startsWith('zone.')) return null
  const name = entity.entity_id.slice('zone.'.length).replace(/_/g, ' ')
  if (!PLACE.test(name)) return null
  const lat = inRange(entity.attributes?.latitude, -90, 90)
  const lon = inRange(entity.attributes?.longitude, -180, 180)
  if (lat === null || lon === null) return null
  // Passive zones only mark a spot; the phone has nothing to watch there.
  if (entity.attributes?.passive === true) return null
  const radius = inRange(entity.attributes?.radius, 10, 100000) ?? 100
  return { name, lat, lon, radius }
}
