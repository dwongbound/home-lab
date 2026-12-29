// Mock source: believable numbers for jarvis, so the page can be built and
// reviewed before anything on the PC is wired up. It returns the same
// Snapshot shape as the live source.
//
// It also keeps a tiny bit of state (is the local model loaded?) so the Unload and
// Load buttons visibly do something in the preview.

import { scoreBand, sleepSummary } from './sleep.mjs'
import { createPickStore } from '../money-picks.mjs'
import { HISTORY_DEFAULT, REPLY_QUOTE_MAX, pageOfTurns } from './history.mjs'
import { DEFAULT_STEP_TYPES, DEFAULT_THINKERS } from './step-types.mjs'
import { SAMPLE_VOICES, sampleWav } from '../voice.mjs'

const DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
const REQUESTS_PER_DAY = [14, 22, 9, 31, 26, 7, 4]
const PC_TIME_ZONE = 'America/Los_Angeles'

/**
 * A smooth, repeatable wiggle of `count` points around `base`, used for the
 * sparklines. `seed` shifts it so each card gets a different shape.
 */
function wave(seed, count, base, spread) {
  const out = []
  for (let i = 0; i < count; i++) {
    const v = base + Math.sin((i + seed) * 0.9) * spread * 0.6 + Math.cos((i + seed) * 0.37) * spread * 0.4
    out.push(Math.round(v * 10) / 10)
  }
  return out
}

/** The Pacific-time calendar day of a moment, "2026-11-18". */
function pacificDay(date) {
  return date.toLocaleDateString('en-CA', { timeZone: 'America/Los_Angeles' })
}

/**
 * The instant that is `hour:minute` on the PC's clock (Pacific) on the same
 * Pacific calendar day as `date`. The server itself may run in UTC, so
 * Date#setHours would put the 9 am run at 1 am in the browser.
 */
export function atPacificTime(date, hour, minute) {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat('en-US', {
      timeZone: PC_TIME_ZONE, hourCycle: 'h23',
      year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric',
    }).formatToParts(date).map((p) => [p.type, Number(p.value)]),
  )
  // How far Pacific wall-clock time is from UTC right now (-7 h or -8 h).
  const wallClockAsUtc = Date.UTC(parts.year, parts.month - 1, parts.day, parts.hour, parts.minute)
  const offsetMs = wallClockAsUtc - Math.floor(date.getTime() / 60_000) * 60_000
  const wantedAsUtc = Date.UTC(parts.year, parts.month - 1, parts.day, hour, minute)
  return new Date(wantedAsUtc - offsetMs).toISOString()
}

/** Monday = 0 ... Sunday = 6, on the PC's clock. */
function pacificWeekdayIndex(date) {
  const short = new Intl.DateTimeFormat('en-US', { timeZone: PC_TIME_ZONE, weekday: 'short' }).format(date)
  return DAYS.indexOf(short)
}

/** Delay helper for the fake actions, so the blocking spinner is visible. */
const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

const PROJECT_URL = 'https://claude.ai/code/project/chan_example'

/**
 * A sample cloud digest, shaped like the one the scheduled task writes
 * (docs/digest.md). Titles are examples, not real threads.
 */
/**
 * What Jarvis is doing in the background, shaped like the live source's
 * parseJobs output: the three main jobs plus the quiet housekeeping.
 */
function mockJobs(t, minutesAgo) {
  const minutesAhead = (min) => new Date(t.getTime() + min * 60_000).toISOString()
  return {
    generatedAt: t.toISOString(),
    jobs: [
      { id: 'lookout', name: 'Lookout', group: 'main', model: 'ornith-1.5:9b', schedule: 'Every 30 min while you’re awake', status: 'ok', lastRun: minutesAgo(11), nextRun: minutesAhead(19), lastResult: 'Checked the drive to volleyball and the weather there; nothing worth a ping.' },
      { id: 'messenger', name: 'Messenger', group: 'main', model: 'claude-opus-5-5', schedule: 'Whenever Lookout raises something, plus the 6 PM digest', status: 'ok', lastRun: minutesAgo(95), nextRun: null, lastResult: 'Sent: leave by 7:05 for Si! Mon.' },
      { id: 'nightly', name: 'Nightly', group: 'main', model: 'claude-opus-5-5', schedule: 'Every night at 3:30 AM', status: 'ok', lastRun: minutesAgo(600), nextRun: minutesAhead(840), lastResult: 'Saved 4 new facts and 2 to-dos, and planned tomorrow.' },
      { id: 'housekeeping-page', name: 'Home page summary', group: 'housekeeping', model: 'claude-haiku-5-5', schedule: 'Hourly, 7 AM to 11 PM', status: 'ok', lastRun: minutesAgo(24), nextRun: minutesAhead(36), lastResult: null },
      { id: 'housekeeping-nutrition', name: 'Nutrition sync', group: 'housekeeping', model: null, schedule: 'Hourly', status: 'ok', lastRun: minutesAgo(40), nextRun: minutesAhead(20), lastResult: null },
      { id: 'housekeeping-google', name: 'Google sign-in check', group: 'housekeeping', model: null, schedule: 'Every 10 min, 8 AM to 10 PM', status: 'ok', lastRun: minutesAgo(3), nextRun: minutesAhead(7), lastResult: null },
    ],
    lookout: {
      checks: ['drive_time', 'place_weather', 'calendar'],
      watching: ['Volleyball at 8 PM: light rain possible after 7'],
      heldBack: [{ text: 'SPY down 0.8%', reason: 'A normal move, not worth a ping.' }],
    },
    messenger: { sentToday: 2, cap: 5, quiet: null },
    running: [
      {
        id: 'r1',
        label: 'Making drive times mention parking',
        state: 'running',
        startedAt: minutesAgo(2),
        model: 'claude-opus-5-5',
        step: 'Running tests',
        stoppable: true,
        steps: [
          { text: 'Read the drive time code', at: minutesAgo(1.5) },
          { text: 'Wrote the change', at: minutesAgo(0.5) },
          { text: 'Running tests', at: null },
        ],
      },
      { id: 'r2', label: 'Saying traffic first', state: 'queued', startedAt: null, model: null, step: null, stoppable: true, steps: [] },
    ],
    finished: [
      {
        id: 'f1',
        label: 'Shorter morning greeting',
        state: 'live',
        startedAt: minutesAgo(58),
        finishedAt: minutesAgo(50),
        model: 'claude-opus-5-5',
        steps: [
          { text: 'Wrote the change', at: minutesAgo(55) },
          { text: 'Ran the tests', at: minutesAgo(52) },
          { text: 'Went live', at: minutesAgo(50) },
        ],
      },
    ],
  }
}

/** A stopped task's steps: the one that was still going ends when he stopped it. */
function stoppedSteps(steps, at) {
  return steps.map((step) => (step.at === null ? { ...step, at } : step))
}

/** The sample jobs with the ones he stopped moved from running to finished. */
function withStopped(jobs, stopped) {
  const running = []
  const finished = []
  for (const task of jobs.running) {
    const at = stopped.get(task.id)
    if (at === undefined) running.push(task)
    else finished.push({ id: task.id, label: task.label, state: 'stopped', startedAt: task.startedAt, finishedAt: at, model: task.model, steps: stoppedSteps(task.steps, at) })
  }
  return { ...jobs, running, finished: [...finished, ...jobs.finished] }
}

function mockDigest(t, minutesAgo) {
  const thread = (id, title, state, min) => ({ id, title, state, lastActivityAt: minutesAgo(min), url: `${PROJECT_URL}?thread=${id}` })
  return {
    updatedAt: minutesAgo(12),
    threadsUpdatedAt: minutesAgo(40),
    threads: [
      thread('t-lab', 'Build glassy home lab admin page', 'working', 2),
      thread('t-oauth', 'Fix unverified app warning on calendar picker', 'blocked', 140),
      thread('t-fantasy', 'Fantasy basketball pickup advisor', 'blocked', 300),
      thread('t-rules', 'Make rule changes org-wide', 'review_ready', 95),
      thread('t-brief', 'Daily briefing and deal watch', 'done', 420),
      thread('t-dinner', 'Anniversary dinner shortlist', 'done', 1500),
    ],
    calendar: [
      { id: 'c1', title: 'Flight block N8318B', start: atPacificTime(t, 15, 0), end: atPacificTime(t, 17, 0), allDay: false, calendar: 'VFF', location: 'Santa Monica Airport', url: 'https://calendar.google.com/calendar/r/day' },
      { id: 'c2', title: 'Worship practice', start: atPacificTime(t, 19, 30), end: atPacificTime(t, 21, 0), allDay: false, calendar: 'Church' },
    ],
    email: [
      { id: 'e1', from: 'Google Cloud', subject: 'OAuth verification: action needed', why: 'Waiting on your scope declaration', url: 'https://mail.google.com/mail/u/0/#inbox' },
      { id: 'e2', from: 'VFF Flying Club', subject: 'November dues', why: 'Due Friday' },
    ],
    deploys: [
      { project: 'tapworship.com', state: 'ready', at: minutesAgo(180), url: 'https://tapworship.com' },
      { project: 'vardafreeflyers.com', state: 'ready', at: minutesAgo(2900), url: 'https://vardafreeflyers.com' },
    ],
    pullRequests: [
      { repo: 'home-lab', number: 2, title: "Match the live source to what's really on jarvis", ci: 'passing', url: 'https://github.com/dwongbound/home-lab/pull/2' },
      { repo: 'worship-scheduler', number: 228, title: 'Calendar picker to staging', ci: 'passing', url: 'https://github.com/dwongbound/worship-scheduler/pull/228' },
    ],
    // Made-up numbers in the shape the digest task writes from Copilot.
    money: {
      netWorth: 48210,
      accounts: [
        { id: 'm1', name: 'Checking', institution: 'Example Bank', kind: 'cash', balance: 6420.55 },
        { id: 'm2', name: 'Savings', institution: 'Example Bank', kind: 'cash', balance: 18250 },
        { id: 'm3', name: 'Sapphire', institution: 'Example Card Co', kind: 'credit', balance: 1284.19 },
        { id: 'm4', name: 'Brokerage', institution: 'Example Invest', kind: 'investment', balance: 24823.64 },
        // An old account with nothing in it: the page tucks these away.
        { id: 'm5', name: 'Old Checking', institution: 'Example Bank', kind: 'cash', balance: 0 },
      ],
      spending: { thisMonth: 1862.4, lastMonthToDate: 2104.75, budget: 4000 },
      categories: [
        { name: 'Food & drink', spent: 512.3, budget: 700 },
        { name: 'Shopping', spent: 388.12, budget: 400 },
        { name: 'Transport', spent: 214.6, budget: 300 },
        { name: 'Subscriptions', spent: 96.97, budget: 120 },
      ],
      recent: [
        { id: 'x1', date: minutesAgo(200), merchant: 'Trader Joe’s', category: 'Food & drink', amount: 64.18, account: 'Sapphire', accountId: 'm3' },
        // Venmo notes arrive with a stray "undefined", and land in Other until sorted.
        { id: 'x5', date: minutesAgo(900), merchant: 'Venmo Alex "undefined"', category: 'Other', amount: 120, account: 'Checking', accountId: 'm1', note: 'Lesson' },
        { id: 'x2', date: minutesAgo(1500), merchant: 'Shell', category: 'Transport', amount: 48.02, account: 'Sapphire', accountId: 'm3', pending: true },
        { id: 'x3', date: minutesAgo(2900), merchant: 'Payroll', category: 'Income', amount: -3450, account: 'Checking', accountId: 'm1' },
        { id: 'x9', date: minutesAgo(3600), merchant: 'Online Transfer To Chk', category: '', amount: 500, account: 'Savings', accountId: 'm2', type: 'transfer' },
        { id: 'x4', date: minutesAgo(4300), merchant: 'Spotify', category: 'Subscriptions', amount: 11.99, account: 'Sapphire', accountId: 'm3' },
        { id: 'x6', date: minutesAgo(5800), merchant: 'Amazon', category: '', amount: 34.5, account: 'Sapphire', accountId: 'm3' },
      ],
      flags: [
        { id: 'f1', text: 'Shopping is at 97% of its budget with 20 days to go' },
      ],
    },
  }
}

/**
 * Creates a mock source. `now` is injectable so tests can pin the clock.
 */
// How long a pretend digest refresh takes.
const MOCK_REFRESH_MS = 4000
// How long the sample Jarvis waits for an approval, like the real one (10 minutes).
const APPROVAL_WAIT_MS = 600_000

/** The digest, stamped with the last pretend refresh that has finished. */
function withRefresh(digest, state) {
  let done = state.digestDoneAt
  if (state.digestReadyAt !== 0 && Date.now() >= state.digestReadyAt) done = state.digestReadyAt
  if (done === 0) return digest
  return { ...digest, updatedAt: new Date(done).toISOString() }
}

/** Made-up notifications, one of each kind (never money: this list shows on shared screens). */
function sampleNotices(t) {
  const minutesAgo = (m) => new Date(t.getTime() - m * 60_000).toISOString()
  return [
    { id: 'n1', kind: 'need', title: 'Send the rehearsal reminder to the band?', body: 'The draft is ready.', source: 'approval', created: minutesAgo(2), approvalId: 'a-demo' },
    { id: 'n2', kind: 'heads', title: 'Low clouds likely at Torrance on Thursday morning', body: '', source: 'lookout', created: minutesAgo(18) },
    { id: 'n3', kind: 'fyi', title: 'Finished tidying the reminder code', body: '', source: 'job', created: minutesAgo(120) },
  ]
}

/** Made-up offers like the ones Jarvis makes when he connects the dots. */
function sampleOffers() {
  return [
    {
      id: 'o-cover',
      title: 'Find a cover for your Sunday bass slot',
      body: 'Sam can’t make it, but Alex is already on keys that morning and plays bass too. I can draft a note asking Alex to switch.',
      startText: 'Yes, draft the note asking Alex to cover bass on Sunday.',
      created: null,
    },
    {
      id: 'o-oil',
      title: 'Book the oil change before your Thursday flight',
      body: 'The plane is 2 hours from its oil change and you’re booked for 3 hours Thursday. I can find a shop slot Wednesday.',
      startText: 'Yes, find an oil change slot on Wednesday.',
      created: null,
    },
  ]
}

/** A made-up night of sleep for `date` (the morning it ended), in the apps' shape. */
function sampleNight(date) {
  return {
    night: date,
    bedtime: `${date}T00:40:00-08:00`,
    wake: `${date}T08:00:00-08:00`,
    minutes: { asleep: 420, inBed: 450, awake: 20, deep: 70, rem: 95, core: 255, unspecified: 0 },
    interruptions: 1,
    vitals: { heartRate: { avg: 54, min: 47 }, hrvMs: 48, hrvRmssdMs: null, respiratoryRate: 14.5, spo2: { avg: 96, min: 91 }, wristTempC: null, wristTempDeltaC: null, breathingDisturbances: null },
    score: 78,
    scoreSource: 'jarvis',
    scoreBand: scoreBand(78),
    scoreParts: { duration: 58, consistency: 9, interruptions: 11 },
    scorePartsMax: { duration: 70, consistency: 15, interruptions: 15 },
    stages: [
      { stage: 'core', start: `${date}T00:40:00-08:00`, end: `${date}T02:10:00-08:00` },
      { stage: 'deep', start: `${date}T02:10:00-08:00`, end: `${date}T03:20:00-08:00` },
      { stage: 'awake', start: `${date}T03:20:00-08:00`, end: `${date}T03:40:00-08:00` },
      { stage: 'rem', start: `${date}T03:40:00-08:00`, end: `${date}T05:15:00-08:00` },
      { stage: 'core', start: `${date}T05:15:00-08:00`, end: `${date}T08:00:00-08:00` },
    ],
  }
}

/** One made-up day of Claude use split by kind, in about the same shares as the sample "today". */
function mockClaudeKinds(usd) {
  const shares = [['chat', 0.44], ['judge', 0.28], ['lookout', 0.2], ['memory', 0.08]]
  return shares.map(([kind, share]) => {
    const part = Math.round(usd * share * 100) / 100
    return { kind, usd: part, tokens: Math.round(part * 1_200_000), calls: Math.max(1, Math.round(part * 12)) }
  })
}

/** One made-up day of Ornith use split by kind of work, most tokens first. */
function mockLocalKinds(calls) {
  const shares = [['lookout', 0.6], ['memory', 0.3], ['chat', 0.1]]
  return shares.map(([kind, share]) => {
    const part = Math.max(1, Math.round(calls * share))
    return { kind, calls: part, tokens: part * 5_400, savedUsd: Math.round(part * 0.7) / 100 }
  })
}

export function createMockSource({ now = () => new Date() } = {}) {
  const state = {
    modelLoaded: true,
    // Whether a screen's night mode last said you were in bed.
    asleep: false,
    // The pretend web chat with Jarvis, oldest first.
    chat: [],
    // Approvals the pretend Jarvis is waiting on: id -> {approval, answer(ok)}.
    approvals: new Map(),
    nextApproval: 1,
    // Nights of sleep the pretend app has sent, by date.
    sleep: new Map(),
    // Pretend things Jarvis remembers (made up: this repo is public).
    facts: sampleFacts(now()),
    // Pretend tasks Jarvis offers (made up), until Start or Hide.
    offers: sampleOffers(),
    // Pretend notifications, until cleared; null until the first snapshot stamps their times.
    notices: null,
    // Pretend playbooks (made up), until edited on the Playbooks page.
    playbooks: samplePlaybooks(now()),
    nextPlaybookId: 10,
    // Pretend reports (made up), until kept or deleted on the Services page.
    reports: sampleReports(now()),
    // Background work he stopped: job id -> when.
    stoppedJobs: new Map(),
    // Devices that asked for pushes.
    pushDevices: [],
    locations: [],
    deviceReports: [],
    healthDaily: [],
    // "That was wrong" flags sent from the chat.
    feedback: [],
    nextFactId: 100,
    // How the pretend Jarvis sounds; the Voice section changes it.
    voice: { voice: 'bm_george', speed: 1, blend: null },
    // When a pretend digest refresh finishes (ms), so the page's
    // "Updating from Jarvis…" can be seen and then clear.
    digestReadyAt: 0,
    // When the last finished one finished, so a new one doesn't hide it.
    digestDoneAt: 0,
    // Sample devices for the Home page. Its buttons change these.
    home: [
      { id: 'climate.thermostat', name: 'Thermostat', kind: 'climate', state: 'heat', available: true, current: 68, target: 70, min: 50, max: 90, step: 1, modes: ['off', 'heat', 'cool', 'heat_cool'] },
      { id: 'light.living_room_lamp', name: 'Living room lamp', kind: 'light', state: 'on', available: true, brightness: 0.6 },
      { id: 'switch.porch_lights', name: 'Porch lights', kind: 'switch', state: 'off', available: true },
      { id: 'media_player.bedroom', name: 'Bedroom speaker', kind: 'media', state: 'playing', available: true, volume: 0.25, detail: 'Hillsong UNITED · Oceans' },
      { id: 'media_player.apple_tv', name: 'Apple TV', kind: 'media', state: 'off', available: true },
      { id: 'media_player.tv', name: 'TV', kind: 'media', state: 'unavailable', available: false },
      { id: 'scene.movie_night', name: 'Movie night', kind: 'scene', state: 'scening', available: true },
    ],
  }
  // Categories picked on the Money page, in memory.
  const picks = createPickStore({ now })

  /** The pretend notifications still unread; made on first use so their times follow the clock. */
  function currentNotices(t) {
    if (state.notices === null) state.notices = sampleNotices(t)
    return state.notices
  }

  return {
    kind: 'mock',

    /** One made-up snapshot of the PC. */
    async snapshot() {
      const t = now()
      const seed = t.getMinutes()
      const loaded = state.modelLoaded
      const minutesAgo = (min) => new Date(t.getTime() - min * 60_000).toISOString()
      const todayIndex = pacificWeekdayIndex(t)

      // Days later in the week haven't happened yet, so they're zero.
      const requests = DAYS.map((day, i) => ({
        day,
        count: i > todayIndex ? 0 : REQUESTS_PER_DAY[i],
        today: i === todayIndex,
      }))

      const cloud = withRefresh(mockDigest(t, minutesAgo), state)
      return {
        generatedAt: t.toISOString(),
        source: 'mock',
        host: { name: 'jarvis', os: 'Windows 11 + Ubuntu 24.04 (WSL 2)', uptimeSec: 6 * 86400 + 4 * 3600 + 12 * 60 },
        metrics: [
          { id: 'ram', label: 'Memory', value: loaded ? 11.4 : 6.9, unit: 'GB', total: 16, history: wave(seed, 24, loaded ? 11 : 7, 1.2) },
          { id: 'gpu', label: 'GPU memory', value: loaded ? 10.1 : 0.6, unit: 'GB', total: 12, history: wave(seed + 3, 24, loaded ? 9.8 : 0.8, 0.6) },
          { id: 'cpu', label: 'Processor', value: 18, unit: '%', total: 100, history: wave(seed + 7, 24, 16, 9) },
          { id: 'disk', label: 'Free on C:', value: 93, unit: 'GB', total: 237, history: wave(seed + 1, 24, 94, 0.8) },
        ],
        requests,
        today: [
          { id: 't1', at: atPacificTime(t, 3, 0), title: 'WSL disk trim', detail: 'Reclaimed 1.8 GB', status: 'done' },
          { id: 't2', at: atPacificTime(t, 9, 0), title: 'Fantasy pickup run', detail: 'Failed: Jarvis is running old code, needs a restart', status: 'failed' },
          { id: 't3', at: atPacificTime(t, 12, 30), title: 'Home Assistant backup', detail: 'Local snapshot, 212 MB', status: 'done' },
          { id: 't4', at: atPacificTime(t, 17, 5), title: 'Porch lights on at sunset', detail: 'Home Assistant automation', status: 'scheduled' },
          { id: 't5', at: atPacificTime(t, 23, 30), title: 'Local model unloads if idle', detail: 'Frees about 6 GB of GPU memory', status: 'scheduled' },
        ],
        activity: [
          { id: 'a1', at: minutesAgo(4), kind: 'jarvis', text: 'Jarvis answered "what time is sunset" in the app' },
          { id: 'a2', at: minutesAgo(38), kind: 'ha', text: 'Living room lamp turned off by the bedtime scene' },
          { id: 'a3', at: minutesAgo(95), kind: 'ollama', text: 'ornith-1.5:9b loaded in 41 s' },
          { id: 'a4', at: minutesAgo(240), kind: 'system', text: 'Ubuntu started by the "Start Ubuntu (WSL)" task' },
          { id: 'a5', at: minutesAgo(610), kind: 'jarvis', text: 'Fantasy pickup run failed with an import error' },
        ],
        services: [
          { id: 'ha', name: 'Home Assistant', detail: '2026.10.2 in Docker', status: 'up', latencyMs: 14, url: 'http://192.168.68.94:8123' },
          { id: 'ollama', name: 'Ollama', detail: loaded ? 'ornith-1.5:9b loaded' : 'No model loaded', status: 'up', latencyMs: 3 },
          { id: 'jarvis', name: 'Jarvis', detail: 'Running, code changed since start · build 142, pending build 143', status: 'degraded', latencyMs: 22, url: 'https://jarvis.snakebird-ph.ts.net:8443' },
        ],
        model: { name: 'ornith-1.5:9b', loaded, vramGb: loaded ? 5.7 : 0, loadSeconds: 41 },
        // Like jarvis: the one local model, unloading after 10 idle minutes.
        models: loaded
          ? [{ name: 'ornith-1.5:9b', role: 'watch', vramGb: 5.7, until: new Date(t.getTime() + 8 * 60_000).toISOString(), parameters: '9.7B', quantization: 'Q4_K_M', contextLength: 8192 }]
          : [],
        // Like jarvis: the speech models always on the card, the local model when loaded.
        gpu: {
          totalMb: 12288,
          usedMb: loaded ? 10350 : 3520,
          utilization: loaded ? 34 : 3,
          users: [
            ...(loaded ? [{ name: 'Ornith', role: 'Local brain', mb: 6580, kind: 'local' }] : []),
            { name: 'Parakeet', role: 'Hears you', mb: 2430, kind: 'speech' },
            { name: 'Kokoro', role: 'Jarvis\'s voice', mb: 560, kind: 'speech' },
            { name: 'Everything else', role: 'Windows, the desktop and drivers', mb: loaded ? 440 : 190, kind: 'other' },
          ],
        },
        // The whole PC's memory and its two disks, with who holds what.
        ram: {
          totalMb: 32768,
          usedMb: loaded ? 17900 : 14200,
          scope: 'pc',
          users: [
            { name: 'Windows', role: 'The desktop and its apps', mb: 6400 },
            { name: 'File cache', role: 'Files Linux keeps handy', mb: 3900 },
            ...(loaded ? [{ name: 'Ollama', role: 'The local model', mb: 3700 }] : []),
            { name: 'Jarvis', role: 'The agent and his speech models', mb: 2100 },
            { name: 'Home Assistant', role: 'Smart home', mb: 900 },
            { name: 'Home page', role: 'This page', mb: 300 },
            { name: 'Everything else', role: 'Other programs', mb: 600 },
          ],
        },
        disks: [
          { id: 'c', name: 'C: drive', usedGb: 216, totalGb: 238, users: [{ name: 'Linux disk', gb: 92 }, { name: 'Windows', gb: 61 }, { name: 'Everything else', gb: 63 }] },
          { id: 'linux', name: 'Linux disk', usedGb: 92, totalGb: 1007, users: [{ name: 'Speech models', gb: 24.5 }, { name: 'Docker', gb: 18.2 }, { name: 'Ollama models', gb: 12.8 }, { name: 'Jarvis data', gb: 6.1 }, { name: 'Everything else', gb: 30.4 }] },
        ],
        // What his background jobs spent on Claude: today against the budget, and the last week.
        claudeUsage: {
          dailyUsd: 6, spentUsd: 2.41, level: 'ok',
          limits: [
            { name: 'session', usedPct: 6, resetsAt: new Date(t.getTime() + 3 * 3_600_000).toISOString() },
            { name: 'weekly', usedPct: 36, resetsAt: new Date(t.getTime() + 4 * 86_400_000).toISOString() },
          ],
          today: [
            { kind: 'chat', usd: 1.9, tokens: 2_400_000, calls: 22 },
            { kind: 'judge', usd: 1.2, tokens: 900_000, calls: 14 },
            { kind: 'lookout', usd: 0.86, tokens: 1_300_000, calls: 31 },
            { kind: 'memory', usd: 0.35, tokens: 410_000, calls: 6 },
          ],
          // About 1.2 million tokens for each dollar, so the bars look alike either way.
          // Each day split by kind in the same shares as today, so picking a day changes the breakdown.
          days: [3.1, 4.76, 2.2, 5.4, 1.9, 3.3, 4.31].map((usd, i) => ({
            date: new Date(t.getTime() - (6 - i) * 86_400_000).toISOString().slice(0, 10),
            usd,
            tokens: Math.round(usd * 1_200_000),
            kinds: mockClaudeKinds(usd),
          })),
        },
        // What Ornith, the local model, did, and what Claude would have charged for it.
        localUsage: {
          model: 'ornith-1.5:9b', tokensPerSec: 38.4,
          today: [
            { kind: 'lookout', calls: 31, tokens: 186_000, savedUsd: 0.24 },
            { kind: 'memory', calls: 12, tokens: 54_000, savedUsd: 0.07 },
            { kind: 'chat', calls: 3, tokens: 9_000, savedUsd: 0.01 },
          ],
          days: [41, 52, 38, 60, 47, 55, 46].map((calls, i) => ({
            date: new Date(t.getTime() - (6 - i) * 86_400_000).toISOString().slice(0, 10),
            calls,
            tokens: calls * 5_400,
            savedUsd: Math.round(calls * 0.7) / 100,
            kinds: mockLocalKinds(calls),
          })),
        },
        cloud,
        home: {
          devices: state.home.map((d) => ({ ...d })),
          readings: [
            { id: 'binary_sensor.balcony_door', name: 'Balcony door', kind: 'door', value: 'open' },
            { id: 'sensor.bedroom_temperature', name: 'Bedroom', kind: 'temperature', value: '70.5', unit: '°F' },
            { id: 'sensor.bedroom_humidity', name: 'Bedroom', kind: 'humidity', value: '46', unit: '%' },
          ],
          weather: { condition: 'partlycloudy', temperature: 61, unit: '°F', humidity: 58, wind: 7, windUnit: 'mph' },
          forecast: [0, 1, 2, 3, 4, 5].map((h) => ({
            at: new Date(Math.floor(t.getTime() / 3_600_000 + 1 + h) * 3_600_000).toISOString(),
            condition: h < 3 ? 'partlycloudy' : 'rainy',
            temperature: 61 - h,
            rain: h < 3 ? 10 : 60,
          })),
          sun: { rising: atPacificTime(t, 6, 41), setting: atPacificTime(t, 16, 52) },
          // A made-up spot, not his real home.
          places: [{ name: 'home', lat: 34.0, lon: -118.4, radius: 150 }],
        },
        jobs: withStopped(mockJobs(t, minutesAgo), state.stoppedJobs),
        moneyPicks: await picks.read(cloud.money.recent),
        offers: { greeting: 'Well, good evening, Dylan! Your 7 PM practice moved to court 2.', offers: state.offers.map((o) => ({ ...o })) },
        notices: currentNotices(t).map((n) => ({ ...n })),
        // Made-up calories for today.
        reports: mockReports(state.reports),
        // The last made-up night and a week of them.
        sleep: sleepSummary(await this.sleepNights({ night: '', days: 7 })),
        nutrition: { date: pacificDay(t), eaten: 1180, goal: 1750, left: 570, burned: 420, protein: 96, proteinGoal: 140, fat: 38, fatGoal: 55, carbs: 110, carbsGoal: 175 },
      }
    },

    /** Saves, clears or re-times Money page category picks, in memory. */
    async money(change) {
      return picks.change(change)
    },

    /** Pretends to load or unload the local model, taking long enough to see the spinner. */
    async action(name) {
      if (name === 'ollama-unload') {
        await delay(1200)
        state.modelLoaded = false
        return { ok: true, message: 'Local model unloaded' }
      }
      if (name === 'ollama-load') {
        await delay(1800)
        state.modelLoaded = true
        return { ok: true, message: 'Local model loaded' }
      }
      return { ok: false, message: `Unknown action: ${name}` }
    },

    /** Pretends to control a device, so the Home page's buttons visibly work. */
    async control(entityId, command, value) {
      const device = state.home.find((d) => d.id === entityId)
      if (!device) return { ok: false, message: 'Not a device' }
      if (!device.available) return { ok: false, message: `${device.name} is unavailable` }
      await delay(400)
      if (command === 'toggle') device.state = device.state === 'on' ? 'off' : 'on'
      else if (command === 'power') device.state = device.state === 'off' ? 'idle' : 'off'
      else if (command === 'playpause') device.state = device.state === 'playing' ? 'paused' : 'playing'
      else if (command === 'brightness') { device.brightness = value; device.state = value > 0 ? 'on' : 'off' }
      else if (command === 'volume') device.volume = value
      else if (command === 'target' && device.kind === 'climate' && typeof value === 'number') device.target = Math.min(device.max, Math.max(device.min, value))
      else if (command === 'mode' && device.kind === 'climate' && device.modes.includes(value)) device.state = value
      else if (command !== 'run') return { ok: false, message: `Can't ${command} that` }
      return { ok: true, message: 'Done' }
    },

    /** The pretend voice settings and the sample voice list. */
    async voice() {
      return { ...state.voice, voices: SAMPLE_VOICES }
    },

    /** Saves the pretend voice, refusing voices that aren't in the list. */
    async setVoice(choice) {
      const known = new Set(SAMPLE_VOICES.map((v) => v.id))
      if (!known.has(choice.voice) || (choice.blend && !known.has(choice.blend.voice2))) {
        return { ok: false, message: 'Jarvis doesn’t have that voice' }
      }
      state.voice = { voice: choice.voice, speed: choice.speed, blend: choice.blend }
      return { ok: true, message: 'Saved. Jarvis sounds like this from his next reply.' }
    },

    /** A made-up sample sound (sample data has no Kokoro). */
    async voiceSample(choice) {
      await delay(300)
      return { ok: true, audio: sampleWav(choice) }
    },

    /** Answers a waiting sample approval; unknown ids were already answered. */
    async answerApproval(id, ok) {
      const waiting = state.approvals.get(id)
      if (!waiting) return { ok: false, gone: true, message: 'That request was already answered or ran out of time' }
      waiting.answer(ok, 'page')
      return { ok: true, message: ok ? 'Approved' : 'Denied' }
    },

    /** Stops a piece of sample background work; one that isn't running is already gone. */
    async stopJob(id) {
      const running = mockJobs(now(), () => null).running
      if (state.stoppedJobs.has(id) || !running.some((task) => task.id === id)) {
        return { ok: false, gone: true, message: 'That one already finished' }
      }
      state.stoppedJobs.set(id, now().toISOString())
      return { ok: true, message: 'Stopped' }
    },

    /** Hide on an offer card: gone for good. */
    async hideOffer(id) {
      state.offers = state.offers.filter((o) => o.id !== id)
      return { ok: true, message: 'Hidden' }
    },

    /** A meal question answered: the pretend Jarvis says what he did. */
    async answerMeal(_key, choice) {
      if (choice === 'same') return { ok: true, message: 'Okay, I won’t log it twice.' }
      if (choice === 'leftovers') return { ok: true, message: 'Logged as leftovers.' }
      return { ok: true, message: 'Logged as a new meal.' }
    },

    /** Clear on notifications: those ids, or all of them, are gone; kept ones stay. */
    async clearNotices(which) {
      const ids = which.ids ?? []
      state.notices = currentNotices(now()).filter((n) => n.kept === true || (which.all !== true && !ids.includes(n.id)))
      return { ok: true, message: 'Cleared' }
    },

    /** Keep on a notice ({id}) marks it kept; on a chat message ({turnId}) adds a kept line for it, once. */
    async keepNotice(what) {
      const notices = currentNotices(now())
      let id = what.id
      if (what.turnId !== undefined) id = `k${what.turnId}`
      let notice = notices.find((n) => n.id === id)
      if (!notice && what.turnId === undefined) return { ok: false, message: 'Jarvis can’t find that message' }
      if (!notice) {
        notice = { id, kind: 'fyi', title: 'A message you kept', body: '', source: 'kept', created: now().toISOString(), turnId: what.turnId }
        notices.unshift(notice)
      }
      notice.kept = true
      return { ok: true, message: 'Kept', notice: { ...notice } }
    },

    /** Letting a kept one go: it leaves the list. */
    async unkeepNotice(id) {
      state.notices = currentNotices(now()).filter((n) => n.id !== id)
      return { ok: true, message: 'Let go' }
    },

    /** An app asking for pushes: remembered so a test can see it arrived. */
    async registerPush(device) {
      state.pushDevices.push(device)
      return { ok: true, message: 'Registered' }
    },

    /** The phone's location: remembered so a test can see it arrived. */
    async sendLocation(sent) {
      state.locations.push(sent)
      return { ok: true, message: 'Sent' }
    },

    /** Focus and battery: remembered so a test can see it arrived. */
    async sendDevice(sent) {
      state.deviceReports.push(sent)
      return { ok: true, message: 'Sent' }
    },

    /** A week of Health: remembered so a test can see it arrived. */
    async sendHealthDaily(sent) {
      state.healthDaily.push(sent)
      return { ok: true, message: 'Sent' }
    },

    /** Night mode on or off: remembered so a test can see it arrived. */
    async setSleep(asleep) {
      state.asleep = asleep
      return { ok: true, message: asleep ? 'Good night' : 'Good morning' }
    },

    /** "That was wrong": kept in memory so a test can see it arrived. */
    async sendFeedback(flag) {
      state.feedback.push(flag)
      return { ok: true, message: 'Thanks. Jarvis will work on it tonight.' }
    },

    /** Sample approvals still waiting. */
    async approvals() {
      return [...state.approvals.values()].map((w) => w.approval)
    },

    /** Sample data has no engine to start. */
    async warm() {
      return true
    },

    /**
     * Pretends Jarvis rewrites the digest, taking a few seconds. An ask
     * during a run pushes its end back, so every page that asks sees the
     * "Updating" state (pages share this sample server in the tests).
     */
    async refreshDigest() {
      const t = Date.now()
      if (t >= state.digestReadyAt) state.digestDoneAt = state.digestReadyAt
      state.digestReadyAt = t + MOCK_REFRESH_MS
      let lastWrite = null
      if (state.digestDoneAt !== 0) lastWrite = new Date(state.digestDoneAt).toISOString()
      return { running: true, lastWrite }
    },

    /** Pretends to be Jarvis, so the Ask box works on sample data. */
    async ask(text) {
      await delay(900)
      return { ok: true, message: sampleReply(text) }
    },

    /**
     * Pretends to be Jarvis's streaming chat: thinks for a moment, then
     * hands the reply over a word at a time, and keeps the conversation
     * so history() can give it back like the PC does.
     */
    async chat(text, caller, onEvent) {
      // Start on an offer card: it's taken, so the card goes away.
      if (caller?.offerId) state.offers = state.offers.filter((o) => o.id !== caller.offerId)
      const at = new Date().toISOString()
      const photos = caller?.images?.length ?? 0
      const turn = { role: 'user', text, at }
      if (photos > 0) turn.images = photos
      // A reply to an earlier message keeps that message's first words, like the real Jarvis.
      const quoted = state.chat[(caller?.replyTo ?? 0) - 1]
      if (quoted) turn.replyTo = { id: caller.replyTo, role: quoted.role, text: quoted.text.slice(0, REPLY_QUOTE_MAX) }
      state.chat.push(turn)
      // The message's number, as the real Jarvis says first.
      onEvent({ type: 'turn', id: state.chat.length })
      await delay(700)
      // A question that needs a lookup shows the orb's working sweep first, like the real Jarvis.
      const work = sampleWork(text)
      if (work) {
        onEvent({ type: 'working', ...work })
        await delay(1800)
        onEvent({ type: 'working_done' })
      }
      let reply = sampleReply(text)
      // A photo: the pretend Jarvis says what he'd do with it.
      if (photos > 0) reply = photos === 1 ? 'Got the photo. That looks like about 520 calories; logged as lunch.' : `Got ${photos} photos. Logged them together as one meal.`
      // Asking him to change a file or run something shows the approval
      // card, and his reply waits for the answer like the real Jarvis.
      const action = sampleAction(text)
      if (action) {
        const approval = {
          id: `a${state.nextApproval++}`,
          tool: action.tool,
          summary: action.summary,
          expires: new Date(Date.now() + APPROVAL_WAIT_MS).toISOString(),
        }
        const ok = await new Promise((resolve) => {
          const timer = setTimeout(() => answer(false, 'timeout'), APPROVAL_WAIT_MS)
          /** Settles this approval once, from the page or the timeout. */
          function answer(yes, by) {
            clearTimeout(timer)
            state.approvals.delete(approval.id)
            onEvent({ type: 'approval_done', id: approval.id, ok: yes, by })
            resolve(yes)
          }
          state.approvals.set(approval.id, { approval, answer })
          onEvent({ type: 'approval', approval })
        })
        reply = ok ? `Sample data: done. ${action.done}` : 'Sample data: okay, I left it alone.'
      }
      // The sample Jarvis always answers as Claude; the real one says "ornith" when he has fallen back.
      onEvent({ type: 'model', model: 'claude-haiku-5-5' })
      for (const piece of reply.split(/(?<=\s)/)) {
        onEvent({ type: 'delta', text: piece })
        await delay(45)
      }
      state.chat.push({ role: 'jarvis', text: reply, at: new Date().toISOString(), model: 'claude-haiku-5-5' })
      onEvent({ type: 'done', ok: true })
    },

    /** The asker closed the app mid-reply; the pretend Jarvis has no phone to push to, so nothing happens. */
    async chatLeft() {},

    /** One page of the sample conversation, oldest first; each turn numbered in the order it was said. */
    async history(_caller, page) {
      const numbered = state.chat.map((turn, index) => ({ ...turn, id: index + 1 }))
      return pageOfTurns(numbered, page ?? { limit: HISTORY_DEFAULT })
    },

    /** The pretend facts, newest first, and a made-up count of saved turns. */
    async memory() {
      const facts = [...state.facts].sort((a, b) => b.learned.localeCompare(a.learned))
      const lastDistill = new Date(now().getTime() - 7 * 3600_000).toISOString()
      return { facts, turns: 1284 + state.chat.length, lastDistill }
    },

    /** The sample memory as a web: a few made-up things and how they connect. */
    async memoryGraph() {
      const nodes = SAMPLE_NODES.map((node) => ({
        id: node.id, type: node.type, name: node.name, group: node.group,
        facts: node.facts.length, links: SAMPLE_LINKS.filter((link) => link.from === node.id || link.to === node.id).length,
        updated: new Date(now().getTime() - DAY_MS).toISOString(),
      }))
      return { nodes, links: SAMPLE_LINKS.map((link) => ({ ...link })) }
    },

    /** One sample thing opened up; `gone` when there's no such id. */
    async memoryNode(id) {
      const found = SAMPLE_NODES.find((node) => node.id === id)
      if (!found) return { node: null, gone: true }
      const updated = new Date(now().getTime() - DAY_MS).toISOString()
      const facts = found.facts.map((text, index) => ({ id: `${id}-f${index + 1}`, text, source: 'chat', updated, confidence: 0.9 }))
      const links = []
      for (const link of SAMPLE_LINKS) {
        // A link shows from both of its ends.
        let otherId = null
        if (link.from === id) otherId = link.to
        if (link.to === id) otherId = link.from
        const other = SAMPLE_NODES.find((node) => node.id === otherId)
        if (other) links.push({ id: other.id, name: other.name, type: other.type, kind: link.kind })
      }
      return { node: { id, type: found.type, name: found.name, aliases: [], group: found.group, facts, links, loops: [] }, gone: false }
    },

    /** Made-up nights of sleep, newest first: one `night`, or the last `days`; a night that was sent is given back as stored. */
    async sleepNights(ask) {
      const dates = []
      if (ask.night) dates.push(ask.night)
      for (let i = 0; !ask.night && i < ask.days; i += 1) dates.push(pacificDay(new Date(now().getTime() - i * 86_400_000)))
      return dates.map((date) => state.sleep.get(date) ?? sampleNight(date))
    },

    /** Remembers one night as the pretend Jarvis would, with a made-up score. */
    async saveSleepNight(night) {
      const stored = { ...sampleNight(night.night), vitals: { ...sampleNight(night.night).vitals, hrvMs: night.hrv_ms ?? null, wristTempC: night.wrist_temp_c ?? null } }
      state.sleep.set(night.night, stored)
      return { ok: true, message: 'Saved', night: stored }
    },

    /** A sample day of food: the same three meals whichever day is asked for. */
    async nutritionDay(date) {
      const t = now()
      const day = date || pacificDay(t)
      const items = [
        { id: 'm1', at: atPacificTime(t, 9, 10), name: 'Greek yogurt with berries', portion: '1 bowl', calories: 240, protein: 22, fat: 6, carbs: 26, hasPhoto: true },
        { id: 'm2', at: atPacificTime(t, 13, 5), name: 'Chicken burrito bowl', portion: '1 bowl', calories: 675, protein: 54, fat: 24, carbs: 67, hasPhoto: true },
        { id: 'm3', at: atPacificTime(t, 16, 30), name: 'Protein shake', portion: '12 oz', calories: 265, protein: 20, fat: 5, carbs: 8, hasPhoto: false },
      ]
      return {
        date: day,
        goals: { calories: 1750, protein: 140, fat: 60, carbs: 160 },
        totals: { calories: 1180, protein: 96, fat: 35, carbs: 101, burned: 420 },
        items,
      }
    },

    /** A sample week: seven days from `start` (or six days back), today part-way there. */
    async nutritionWeek(start) {
      const t = now()
      const eaten = [1690, 1820, 1540, 1760, 2010, 1480, 1180]
      const first = start ? new Date(`${start}T12:00:00Z`) : new Date(t.getTime() - 6 * 86_400_000)
      const days = eaten.map((calories, i) => ({ date: pacificDay(new Date(first.getTime() + i * 86_400_000)), calories, goal: 1750, protein: 90 + i * 9, proteinGoal: 140, fat: 40 + i * 3, fatGoal: 55, carbs: 120 + i * 10, carbsGoal: 175 }))
      return { start: days[0].date, days }
    },

    /** A one-pixel stand-in picture for the sample meals that have a photo (m1, m2); the rest have none. */
    async mealPhoto(id) {
      if (id !== 'm1' && id !== 'm2') return { ok: false, gone: true, message: 'No photo for that meal' }
      const pixel = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='
      return { ok: true, type: 'image/png', bytes: Uint8Array.from(atob(pixel), (c) => c.charCodeAt(0)) }
    },

    /** `count` made-up days ending at `end` (today when ''), newest first; the pretend log starts 30 days back. */
    async nutritionDays(end, count) {
      const last = end ? new Date(`${end}T20:00:00Z`) : now()
      const earliest = pacificDay(new Date(now().getTime() - 30 * 86_400_000))
      const days = []
      for (let i = 0; i < count; i += 1) {
        const day = await this.nutritionDay(pacificDay(new Date(last.getTime() - i * 86_400_000)))
        // Before the log began there's nothing to show.
        if (day.date < earliest) day.items = []
        days.push(day)
      }
      return { days, earliest }
    },

    /** Finds sample past moments containing the words searched for. */
    async searchMemory(query) {
      const words = query.toLowerCase().split(/\s+/).filter(Boolean)
      if (words.length === 0) return []
      const all = [...sampleHits(now()), ...state.chat.map((t) => ({ chat: 'web', role: t.role, text: t.text, at: t.at }))]
      return all.filter((h) => words.some((w) => h.text.toLowerCase().includes(w))).slice(0, 8)
    },

    /** Remembers or forgets one pretend fact. */
    async changeMemory(change) {
      if (change?.op === 'remember' && typeof change.text === 'string' && change.text.trim()) {
        state.facts.push({ id: `f${state.nextFactId++}`, text: change.text.trim(), learned: now().toISOString(), from: 'you' })
        return { ok: true, message: 'Jarvis will remember that' }
      }
      if (change?.op === 'forget') {
        const before = state.facts.length
        state.facts = state.facts.filter((f) => f.id !== change.id)
        if (state.facts.length < before) return { ok: true, message: 'Forgotten' }
        return { ok: false, message: 'Jarvis didn’t have that one' }
      }
      return { ok: false, message: 'Send {"op": "remember", "text"} or {"op": "forget", "id"}' }
    },

    /** The pretend playbooks, and the sample devices their steps can use. */
    async playbooks() {
      const controllable = state.home.filter((d) => d.kind !== 'scene')
      return {
        playbooks: state.playbooks.map((r) => ({ ...r })),
        options: {
          devices: controllable.map((d) => ({ entity: d.id, name: d.name, kind: d.kind, commands: sampleCommands(d.kind) })),
          scenes: state.home.filter((d) => d.kind === 'scene').map((d) => ({ entity: d.id, name: d.name })),
          apps: [{ entity: 'media_player.apple_tv', name: 'Apple TV', apps: ['Jarvis', 'Netflix', 'YouTube', 'Music'] }],
          zones: ['home'],
          jobs: [{ id: 'nightly', name: 'The nightly self-improvement pass' }],
          thinkers: DEFAULT_THINKERS,
          stepTypes: DEFAULT_STEP_TYPES,
        },
      }
    },

    /** A pretend report's page, or `gone` when it was deleted. */
    async reportHtml(id) {
      const report = state.reports.find((r) => r.id === id)
      if (!report) return { html: null, gone: true }
      return { html: sampleReportHtml(report), gone: false }
    },

    /** Keeps, lets go of, or deletes one pretend report. */
    async changeReport(change) {
      const report = state.reports.find((r) => r.id === change?.id)
      if (!report) return { ok: false, message: 'That report is already gone' }
      if (change.op === 'delete') {
        state.reports = state.reports.filter((r) => r !== report)
        return { ok: true, message: 'Deleted' }
      }
      report.kept = change.keep === true
      report.keepDays = change.days ?? REPORT_KEEP_DAYS
      if (report.kept) return { ok: true, message: 'Keeping it until you change that' }
      if (report.keepDays === 30) return { ok: true, message: 'Keeping it 1 month' }
      if (report.keepDays === 90) return { ok: true, message: 'Keeping it 3 months' }
      return { ok: true, message: 'Keeping it 2 weeks' }
    },

    /** The kinds of step the pretend Jarvis knows: the built-in list. */
    async stepTypes() {
      return DEFAULT_STEP_TYPES
    },

    /** A pretend draft of a playbook from a few words. */
    async draftPlaybook(text) {
      return { ok: true, playbook: sampleDraft(text) }
    },

    /** Saves, deletes or pretends to run one playbook, in memory. */
    async changePlaybook(change) {
      if (change?.op === 'save') {
        const known = state.playbooks.findIndex((r) => r.id === change.playbook.id)
        if (known >= 0) {
          state.playbooks[known] = { ...state.playbooks[known], ...change.playbook }
          return { ok: true, message: 'Saved' }
        }
        state.playbooks.push({ ...change.playbook, madeBy: 'dylan', id: `r${state.nextPlaybookId++}` })
        return { ok: true, message: 'Saved' }
      }
      const playbook = state.playbooks.find((r) => r.id === change?.id)
      if (!playbook) return { ok: false, message: 'Jarvis doesn’t have that playbook' }
      if (change.op === 'delete') {
        state.playbooks = state.playbooks.filter((r) => r !== playbook)
        return { ok: true, message: 'Deleted' }
      }
      // A pretend run: every step works, and every done item holds.
      const steps = playbook.steps.length
      const checks = playbook.done.map((item) => ({ item, ok: true, why: '' }))
      let detail = steps === 1 ? 'Ran 1 step' : `Ran ${steps} steps`
      if (checks.length === 1) detail += ', the check passed'
      if (checks.length > 1) detail += `, all ${checks.length} checks passed`
      playbook.lastRun = { at: now().toISOString(), ok: true, detail, checks }
      return { ok: true, message: detail, checks }
    },
  }
}

/**
 * A pretend draft from a description: named after its first words, at a time
 * when the words give one ("11 pm"), with one step for Jarvis holding the words.
 */
function sampleDraft(text) {
  const words = text.split(/\s+/).slice(0, 4).join(' ')
  let trigger = { type: 'manual' }
  const clock = /\b(\d{1,2})\s*(am|pm)\b/i.exec(text)
  if (clock) {
    let hour = Number(clock[1]) % 12
    if (clock[2].toLowerCase() === 'pm') hour += 12
    trigger = { type: 'time', at: `${String(hour).padStart(2, '0')}:00`, days: [] }
  }
  const { madeBy: _madeBy, ...blank } = blankSample()
  return {
    ...blank,
    name: words.charAt(0).toUpperCase() + words.slice(1),
    enabled: true,
    purpose: text.slice(0, 200),
    trigger,
    steps: [{ type: 'think', text, model: 'auto' }],
    done: ['It did what I asked'],
    edgeCases: ['This is the demo page, so the whole job is one step for Jarvis.'],
  }
}

/** What a sample device of each kind can be told to do in a playbook. */
function sampleCommands(kind) {
  // The same commands Jarvis offers for each kind (Home Assistant service names).
  if (kind === 'climate') return ['turn_on', 'turn_off', 'set_temperature', 'set_hvac_mode']
  if (kind === 'media') return ['turn_on', 'turn_off', 'media_play', 'media_pause', 'media_stop', 'volume_set', 'select_source']
  return ['turn_on', 'turn_off', 'toggle']
}

/** The parts of a sample playbook that are the same for all of them: nothing written yet. */
function blankSample() {
  return { purpose: '', whenToUse: '', inputs: [], decisions: [], done: [], edgeCases: [], standard: '', badVersion: '', madeBy: 'dylan' }
}

/** Made-up playbooks for the sample Playbooks page: bedtime, getting home and planning the week. */
function samplePlaybooks(t) {
  return [
    {
      ...blankSample(),
      id: 'r1',
      name: 'Bedtime',
      enabled: true,
      purpose: 'Shut the place down for the night.',
      trigger: { type: 'asleep' },
      steps: [
        { type: 'device', entity: 'light.living_room_lamp', command: 'turn_off' },
        { type: 'device', entity: 'switch.porch_lights', command: 'turn_off' },
        { type: 'device', entity: 'media_player.apple_tv', command: 'turn_off' },
        { type: 'device', entity: 'climate.thermostat', command: 'set_temperature', value: 66 },
      ],
      done: ['Every light is off', 'The thermostat reads 66'],
      lastRun: {
        at: new Date(t.getTime() - 9 * 3600_000).toISOString(),
        ok: true,
        detail: 'Ran 4 steps, all 2 checks passed',
        checks: [{ item: 'Every light is off', ok: true, why: '' }, { item: 'The thermostat reads 66', ok: true, why: '' }],
      },
    },
    {
      ...blankSample(),
      id: 'r2',
      name: 'Arrive home',
      enabled: true,
      trigger: { type: 'arrive', zone: 'home', minAway: 15 },
      steps: [{ type: 'app', entity: 'media_player.apple_tv', app: 'Jarvis' }],
    },
    {
      ...blankSample(),
      id: 'r3',
      name: 'Plan my week',
      enabled: false,
      purpose: 'A short plan for the week ahead, every Sunday night.',
      whenToUse: 'When I ask what my week looks like, or to prep for the week.',
      trigger: { type: 'time', at: '20:00', days: ['sun'] },
      inputs: [{ name: 'Calendars', where: 'Dylan Wong, Work, Church, Volleyball' }],
      steps: [
        { type: 'think', text: 'Read next week’s calendar and list each day’s fixed events', model: 'worker' },
        { type: 'think', text: 'Write a short plan: busiest day, free evenings, anything to prepare', model: 'claude' },
        { type: 'notify', text: 'Your week plan is in the chat' },
      ],
      decisions: [{ if: 'Two events overlap', then: 'Say so at the top instead of picking one' }],
      done: ['Every day Monday to Sunday is covered', 'Nothing before 9 AM is missed'],
      edgeCases: ['An all-day event hides a timed one on the same day'],
      standard: 'Short enough to read in a minute.',
      badVersion: 'A list of every event with no judgment about what matters.',
    },
  ]
}

/** Made-up things for the sample memory web (this repo is public, so nothing real). */
const SAMPLE_NODES = [
  { id: 'n-you', type: 'person', name: 'You', group: 'People', facts: ['Prefers short answers out loud, details in text.'] },
  { id: 'n-volleyball', type: 'routine', name: 'Tuesday volleyball', group: 'Routines', facts: ['Plays on Tuesday nights.', 'A rain warning before 6 pm is useful.'] },
  { id: 'n-lamp', type: 'preference', name: 'The big light', group: 'Home', facts: ['Calls the living room lamp "the big light".'] },
  { id: 'n-park', type: 'place', name: 'The park courts', group: 'Places', facts: ['Outdoor courts, so weather matters.'] },
]

/** How the sample things connect. */
const SAMPLE_LINKS = [
  { from: 'n-you', to: 'n-volleyball', kind: 'does' },
  { from: 'n-volleyball', to: 'n-park', kind: 'at' },
  { from: 'n-you', to: 'n-lamp', kind: 'prefers' },
]

/** Made-up facts for the sample memory, learned over the last few days. */
function sampleFacts(t) {
  const daysAgo = (d) => new Date(t.getTime() - d * 86_400_000).toISOString()
  return [
    { id: 'f1', text: 'Calls the living room lamp "the big light".', learned: daysAgo(0.3), from: 'nightly' },
    { id: 'f2', text: 'Wants weather in °F and wind in knots.', learned: daysAgo(1.3), from: 'nightly' },
    { id: 'f3', text: 'Plays volleyball on Tuesday nights; a rain warning before 6 pm is useful.', learned: daysAgo(2.3), from: 'nightly' },
    { id: 'f4', text: 'Prefers short answers out loud, details in text.', learned: daysAgo(3), from: 'you' },
    { id: 'f5', text: 'Unloads the local model before gaming.', learned: daysAgo(5.3), from: 'nightly' },
  ]
}

const REPORT_KEEP_DAYS = 14
const DAY_MS = 86_400_000

/** Made-up reports for the sample Reports panel (this repo is public). */
function sampleReports(t) {
  const daysAgo = (d) => new Date(t.getTime() - d * DAY_MS).toISOString()
  return [
    { id: 'rep-speakers', title: 'Bookshelf speakers under $400', summary: 'Five pairs compared on sound, size and price, with a pick for a small room.', created: daysAgo(0.1), kept: false, bytes: 184_000 },
    { id: 'rep-week', title: 'Week in review', summary: 'What got done, what slipped, and what is coming up next week.', created: daysAgo(6), kept: true, bytes: 96_500 },
    { id: 'rep-trip', title: 'Weekend trip options', summary: 'Three places within a four-hour drive, with rough costs and what to do there.', created: daysAgo(9), kept: false, bytes: 412_000 },
  ]
}

/** The pretend reports as the snapshot carries them: newest first, with each one's end date and the totals. */
function mockReports(reports) {
  const list = [...reports]
    .sort((a, b) => b.created.localeCompare(a.created))
    .map((r) => {
      // Kept for its own number of days when one was picked, else the usual two weeks; for good has no end.
      let expires = null
      let keepDays = null
      if (!r.kept) {
        keepDays = r.keepDays ?? REPORT_KEEP_DAYS
        expires = new Date(Date.parse(r.created) + keepDays * DAY_MS).toISOString()
      }
      return { ...r, keepDays, expires }
    })
  let totalBytes = 0
  for (const r of reports) totalBytes += r.bytes
  return { reports: list, totalBytes, keepDays: REPORT_KEEP_DAYS, maxBytes: 200_000_000 }
}

/** A small stand-in page for a pretend report. */
function sampleReportHtml(report) {
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${report.title}</title>
<style>
  body { font: 17px/1.6 system-ui, sans-serif; margin: 0 auto; padding: 32px 20px; max-width: 44rem; background: #14161c; color: #e9e6df; }
  h1 { font-size: 1.6rem; }
  table { border-collapse: collapse; width: 100%; }
  th, td { text-align: left; padding: 8px; border-bottom: 1px solid #3a3d47; }
</style>
</head>
<body>
<h1>${report.title}</h1>
<p>${report.summary}</p>
<table>
<tr><th>Option</th><th>Why</th></tr>
<tr><td>First</td><td>A sample row, since this is the demo page.</td></tr>
<tr><td>Second</td><td>Another sample row.</td></tr>
</table>
</body>
</html>
`
}

/** Made-up past moments for the sample memory search. */
function sampleHits(t) {
  const daysAgo = (d) => new Date(t.getTime() - d * 86_400_000).toISOString()
  return [
    { chat: 'telegram', role: 'user', text: 'Remind me to check the weather before volleyball on Tuesday', at: daysAgo(2.4) },
    { chat: 'voice', role: 'jarvis', text: 'The big light is on at 60 percent.', at: daysAgo(0.5) },
    { chat: 'web', role: 'user', text: 'Turn the big light off when I start gaming', at: daysAgo(4.1) },
    { chat: 'siri', role: 'jarvis', text: "Tomorrow looks clear, 68 and light wind, good flying weather.", at: daysAgo(6.2) },
  ]
}

/**
 * The sample "write a file" or "run a command" a question asks for, or null.
 * Real Jarvis decides this himself; here a few words stand in for it.
 */
function sampleAction(text) {
  const q = text.toLowerCase()
  // Asking him to change himself: one plain question, no file paths.
  if (q.includes('your code') || q.includes('change yourself')) {
    return { tool: 'change_code', summary: 'Is it OK if I change my code so drive times mention parking?', done: 'Starting that now. I’ll tell you when it’s ready.' }
  }
  if (q.includes('run ') || q.includes('restart')) {
    return { tool: 'run_command', summary: 'sudo systemctl restart jarvis', done: 'Jarvis restarted.' }
  }
  if (q.includes('write') || q.includes('edit') || q.includes('note')) {
    return { tool: 'edit_file', summary: 'edit ~/notes/todo.md (1 lines)\n+ - Book the rental car for Dallas', done: 'The note is saved.' }
  }
  return null
}

/**
 * A canned reply for the preview, so the chat has something real-sounding
 * to type out. A few topics get a longer answer; anything else says where
 * the real one would come from.
 */
/** The status line for a sample question that needs a lookup, or null. */
function sampleWork(text) {
  const q = text.toLowerCase()
  if (q.includes('traffic') || q.includes('drive')) return { label: 'Checking traffic.', kind: 'drive' }
  if (q.includes('today') || q.includes('schedule') || q.includes('calendar')) return { label: 'Checking your calendar.', kind: 'calendar' }
  if (q.includes('weather')) return { label: 'Checking the weather.', kind: 'weather' }
  return null
}

function sampleReply(text) {
  const q = text.toLowerCase()
  if (q.includes('traffic') || q.includes('drive')) {
    return 'Sample data: about 35 minutes to Disneyland right now, heavier than usual on the 5. Leave by 6:10 to make a 7 o’clock entry.'
  }
  if (q.includes('light') || q.includes('lamp')) {
    return 'Sample data: the living room lamp is on at 60%, and the porch light turns on at sunset, around 4:55 tonight. Want me to switch the lamp off?'
  }
  if (q.includes('today') || q.includes('schedule') || q.includes('calendar')) {
    return 'Sample data: you have volleyball at 7:30 tonight and a study block for the written test at 10. Nothing else until tomorrow morning.'
  }
  if (q.includes('weather')) {
    return 'Sample data: 68 and clear in West LA right now, dropping to 55 overnight. Light wind at Torrance, good flying weather tomorrow morning.'
  }
  return `Sample data: on the PC, Jarvis would answer "${text}" here.`
}
