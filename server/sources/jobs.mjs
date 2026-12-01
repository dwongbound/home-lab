// Jarvis's background jobs (GET /jobs on its local API), cleaned up for the
// page: Lookout (ornith, every 30 min), Messenger (Claude, everything that
// reaches Dylan), Nightly (Opus at 3:30 AM) and the quiet housekeeping.
// Jarvis writes snake_case; the page uses camelCase. Anything malformed is
// dropped rather than shown half-broken.

const STATUSES = new Set(['ok', 'running', 'error', 'paused'])
const MAX_LIST = 12
const MAX_STEPS = 40

/** A string, or null when it's missing or not text. */
function text(value) {
  if (typeof value === 'string' && value.trim() !== '') return value.trim()
  return null
}

/** An ISO time string the browser can parse, or null. */
function time(value) {
  if (typeof value !== 'string') return null
  if (Number.isNaN(Date.parse(value))) return null
  return value
}

/** The plain strings in a list, at most MAX_LIST of them. */
function texts(list) {
  if (!Array.isArray(list)) return []
  const out = []
  for (const item of list) {
    const t = text(item)
    if (t !== null) out.push(t)
  }
  return out.slice(0, MAX_LIST)
}

/**
 * What one piece of background work has done so far, oldest first, for the
 * apps' task drawer (Dylan 2026-11-30): each `{text, at}`, where `at` is when
 * that step finished and null on the one still going. The newest MAX_STEPS
 * are kept; empty on a Jarvis that doesn't list steps.
 */
function parseSteps(list) {
  if (!Array.isArray(list)) return []
  const out = []
  for (const raw of list) {
    const t = text(raw?.text)
    if (t !== null) out.push({ text: t, at: time(raw.at) })
  }
  return out.slice(-MAX_STEPS)
}

/** One job, or null when it has no id or name. */
function parseJob(raw) {
  const id = text(raw?.id)
  const name = text(raw?.name)
  if (id === null || name === null) return null
  let status = 'ok'
  if (STATUSES.has(raw.status)) status = raw.status
  let group = 'main'
  if (raw.group === 'housekeeping') group = 'housekeeping'
  return {
    id,
    name,
    group,
    model: text(raw.model),
    schedule: text(raw.schedule),
    status,
    lastRun: time(raw.last_run),
    nextRun: time(raw.next_run),
    lastResult: text(raw.last_result),
  }
}

/** What Lookout looked at, is keeping an eye on and decided not to send. */
function parseLookout(raw) {
  if (raw === null || typeof raw !== 'object') return null
  const heldBack = []
  if (Array.isArray(raw.held_back)) {
    for (const item of raw.held_back) {
      const t = text(item?.text)
      if (t !== null) heldBack.push({ text: t, reason: text(item.reason) })
    }
  }
  return { checks: texts(raw.checks), watching: texts(raw.watching), heldBack: heldBack.slice(0, MAX_LIST) }
}

/** How many pings went out today against the cap, and why it's quiet if it is. */
function parseMessenger(raw) {
  if (raw === null || typeof raw !== 'object') return null
  if (!Number.isInteger(raw.sent_today) || !Number.isInteger(raw.cap)) return null
  return { sentToday: raw.sent_today, cap: raw.cap, quiet: text(raw.quiet) }
}

/**
 * The work Dylan sent off to run in the background (a change to Jarvis's
 * code, say), still going or waiting its turn. Finished ones aren't listed.
 * `model` is the raw name of the model doing it (as on chat turns), or null
 * when plain code is; `step` is one line on where it's at ("Running tests").
 * `stoppable` is true only when Jarvis says this one can be stopped safely
 * right now, so an older Jarvis (no flag) never offers Stop.
 * `steps` is everything it has done so far (see parseSteps).
 */
function parseRunning(list) {
  if (!Array.isArray(list)) return []
  const out = []
  for (const raw of list) {
    const id = text(raw?.id)
    const label = text(raw?.label)
    if (id === null || label === null) continue
    let state = 'running'
    if (raw.state === 'queued') state = 'queued'
    out.push({
      id,
      label,
      state,
      startedAt: time(raw.started_at),
      model: text(raw.model),
      step: text(raw.step),
      stoppable: raw.stoppable === true,
      steps: parseSteps(raw.steps),
    })
  }
  return out.slice(0, MAX_LIST)
}

const ENDINGS = new Set(['live', 'failed', 'nothing', 'stopped'])

/**
 * Background work that finished today, newest first: `live` = it's in use,
 * `failed` = it didn't make it, `nothing` = there was nothing to change,
 * `stopped` = Dylan stopped it part way. `startedAt` and `steps` say how long
 * it took and what it did along the way (null and empty on an older Jarvis).
 * Empty on a Jarvis that doesn't list them.
 */
function parseFinished(list) {
  if (!Array.isArray(list)) return []
  const out = []
  for (const raw of list) {
    const id = text(raw?.id)
    const label = text(raw?.label)
    if (id === null || label === null || !ENDINGS.has(raw.state)) continue
    out.push({
      id,
      label,
      state: raw.state,
      startedAt: time(raw.started_at),
      finishedAt: time(raw.finished_at),
      model: text(raw.model),
      steps: parseSteps(raw.steps),
    })
  }
  return out.slice(0, MAX_LIST)
}

/** The whole /jobs answer for the page, or null when it isn't one. */
export function parseJobs(body) {
  if (body === null || typeof body !== 'object' || !Array.isArray(body.jobs)) return null
  const jobs = []
  for (const raw of body.jobs) {
    const job = parseJob(raw)
    if (job !== null) jobs.push(job)
  }
  return {
    generatedAt: time(body.generated_at),
    jobs,
    lookout: parseLookout(body.lookout),
    messenger: parseMessenger(body.messenger),
    running: parseRunning(body.running),
    finished: parseFinished(body.finished),
  }
}

/** A job id as Jarvis writes them: letters, digits, dot, dash, underscore, colon. */
export function isJobId(value) {
  return typeof value === 'string' && /^[\w.:-]{1,64}$/.test(value)
}
