// What Jarvis's local model (Ornith, on the PC's graphics card) has done, for
// the apps' Usage screen beside Claude (Dylan 2026-12-01: "add a toggle
// between claude and ornith. include the ornith stats"). Jarvis counts it and
// answers GET /local/usage; this file checks his answer and renames it.
// Calls, tokens and speed, plus what the same calls would have cost on Claude
// (Dylan 2026-12-01, for the Vs tab: "i want to see how much im saving for
// having ornith locally").

const MAX_KINDS = 20
const MAX_DAYS = 7
const DAY = /^\d{4}-\d{2}-\d{2}$/

/** A whole number of zero or more, or null when Jarvis doesn't say. */
function count(value) {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) return null
  return Math.round(value)
}

/** A number of zero or more to one decimal, or null. */
function decimal(value) {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) return null
  return Math.round(value * 10) / 10
}

/** Dollars of zero or more rounded to cents, or null when Jarvis doesn't say. */
function dollars(value) {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) return null
  return Math.round(value * 100) / 100
}

/**
 * One list of use by kind of work (today's, or one day's), most tokens first, at most 20.
 * A row without a kind or a call count is dropped; an empty list when it isn't a list.
 */
function parseKinds(raw) {
  const kinds = []
  for (const row of Array.isArray(raw) ? raw.slice(0, MAX_KINDS) : []) {
    if (typeof row?.kind !== 'string' || row.kind.trim() === '') continue
    const calls = count(row.calls)
    if (calls === null) continue
    kinds.push({ kind: row.kind.trim().slice(0, 40), calls, tokens: count(row.tokens), savedUsd: dollars(row.saved_usd) })
  }
  kinds.sort((a, b) => (b.tokens ?? 0) - (a.tokens ?? 0) || b.calls - a.calls)
  return kinds
}

/**
 * Jarvis's local-model use as the apps': `{model, tokensPerSec, today, days}`.
 * `today` is use by kind of work ("lookout", "chat", "talk"…), most tokens first;
 * `days` is the last seven, oldest first, each with its own `kinds` breakdown. Each row's `savedUsd` is what Claude would
 * have charged for the same calls at API prices (Jarvis's `saved_usd`), null when
 * he doesn't say. Null when there's no day list (an older Jarvis).
 */
export function parseLocalUsage(raw) {
  if (!Array.isArray(raw?.days)) return null
  let model = null
  if (typeof raw.model === 'string' && raw.model.trim() !== '') model = raw.model.trim().slice(0, 60)
  const today = parseKinds(raw.today)
  const days = []
  for (const row of raw.days) {
    const calls = count(row?.calls)
    if (typeof row?.date !== 'string' || !DAY.test(row.date) || calls === null) continue
    // `kinds` = that day's use by kind, so the apps can show one day's breakdown (Dylan 2026-12-04); empty on an older Jarvis.
    days.push({ date: row.date, calls, tokens: count(row.tokens), savedUsd: dollars(row.saved_usd), kinds: parseKinds(row.kinds) })
  }
  days.sort((a, b) => a.date.localeCompare(b.date))
  return { model, tokensPerSec: decimal(raw.tokens_per_sec), today, days: days.slice(-MAX_DAYS) }
}
