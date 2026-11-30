// Jarvis's GET /jobs answer, cleaned up for the page by parseJobs.
import { describe, expect, it } from 'vitest'
import { isJobId, parseJobs } from '../../server/sources/jobs.mjs'

describe('parseJobs', () => {
  it('turns snake_case into the page shape and drops broken rows', () => {
    const out = parseJobs({
      generated_at: '2026-11-13T01:00:00-08:00',
      jobs: [
        { id: 'lookout', name: 'Lookout', group: 'main', model: 'ornith-1.5:9b', schedule: 'Every 30 min', status: 'running', last_run: '2026-11-13T00:50:00-08:00', next_run: 'soon', last_result: ' Checked the drive. ' },
        { id: 'housekeeping-unload', name: 'Model unload', group: 'housekeeping', status: 'weird' },
        { name: 'No id' },
        'junk',
      ],
      lookout: { checks: ['drive_time', 3], watching: [], held_back: [{ text: 'SPY down', reason: 'Normal.' }, { reason: 'no text' }] },
      messenger: { sent_today: 1, cap: 5, quiet: '' },
      running: [
        { id: 'r1', label: ' Making drive times mention parking ', state: 'running', started_at: '2026-11-13T00:58:00-08:00', model: 'claude-opus-5-5', step: ' Running tests ', stoppable: true, steps: [{ text: ' Wrote the change ', at: '2026-11-13T00:59:00-08:00' }, { at: '2026-11-13T00:59:30-08:00' }, 'junk', { text: 'Running tests', at: 'soon' }] },
        { id: 'r2', label: 'Saying traffic first', state: 'queued', stoppable: 'yes', steps: 'none' },
        { id: 'r3', label: 'Odd state', state: 'exploded', started_at: 'not a time' },
        { label: 'no id' },
      ],
    })
    expect(out?.jobs).toEqual([
      { id: 'lookout', name: 'Lookout', group: 'main', model: 'ornith-1.5:9b', schedule: 'Every 30 min', status: 'running', lastRun: '2026-11-13T00:50:00-08:00', nextRun: null, lastResult: 'Checked the drive.' },
      { id: 'housekeeping-unload', name: 'Model unload', group: 'housekeeping', model: null, schedule: null, status: 'ok', lastRun: null, nextRun: null, lastResult: null },
    ])
    expect(out?.lookout).toEqual({ checks: ['drive_time'], watching: [], heldBack: [{ text: 'SPY down', reason: 'Normal.' }] })
    expect(out?.messenger).toEqual({ sentToday: 1, cap: 5, quiet: null })
    // Background work he sent off: trimmed, unknown states read as running, rows without an id dropped,
    // and stoppable only when Jarvis says exactly true. Steps keep their order; one with no text is
    // dropped and a time that can't be read means "still going".
    expect(out?.running).toEqual([
      {
        id: 'r1',
        label: 'Making drive times mention parking',
        state: 'running',
        startedAt: '2026-11-13T00:58:00-08:00',
        model: 'claude-opus-5-5',
        step: 'Running tests',
        stoppable: true,
        steps: [
          { text: 'Wrote the change', at: '2026-11-13T00:59:00-08:00' },
          { text: 'Running tests', at: null },
        ],
      },
      { id: 'r2', label: 'Saying traffic first', state: 'queued', startedAt: null, model: null, step: null, stoppable: false, steps: [] },
      { id: 'r3', label: 'Odd state', state: 'running', startedAt: null, model: null, step: null, stoppable: false, steps: [] },
    ])
  })

  it('lists what finished today, dropping rows with no id or an unknown ending', () => {
    const out = parseJobs({
      jobs: [],
      finished: [
        { id: 'f1', label: ' Shorter greeting ', state: 'live', started_at: '2026-11-19T03:12:00-08:00', finished_at: '2026-11-19T03:20:00-08:00', model: 'claude-fable-5-2', steps: [{ text: 'Ran the tests', at: '2026-11-19T03:18:00-08:00' }] },
        { id: 'f2', label: 'Odd', state: 'exploded' },
        { id: 'f3', label: 'Longer goodbye', state: 'stopped' },
        { label: 'no id', state: 'failed' },
      ],
    })
    expect(out?.finished).toEqual([
      {
        id: 'f1',
        label: 'Shorter greeting',
        state: 'live',
        startedAt: '2026-11-19T03:12:00-08:00',
        finishedAt: '2026-11-19T03:20:00-08:00',
        model: 'claude-fable-5-2',
        steps: [{ text: 'Ran the tests', at: '2026-11-19T03:18:00-08:00' }],
      },
      { id: 'f3', label: 'Longer goodbye', state: 'stopped', startedAt: null, finishedAt: null, model: null, steps: [] },
    ])
  })

  it('keeps only the newest 40 steps of a long task', () => {
    const steps = []
    for (let n = 1; n <= 45; n += 1) steps.push({ text: `Step ${n}`, at: null })
    const out = parseJobs({ jobs: [], running: [{ id: 'r1', label: 'Long one', steps }] })
    expect(out?.running[0].steps).toHaveLength(40)
    expect(out?.running[0].steps[0].text).toBe('Step 6')
    expect(out?.running[0].steps[39].text).toBe('Step 45')
  })

  it('is null for anything that isn’t a jobs answer', () => {
    expect(parseJobs(null)).toBeNull()
    expect(parseJobs({ jobs: 'no' })).toBeNull()
    expect(parseJobs({ jobs: [] })).toEqual({ generatedAt: null, jobs: [], lookout: null, messenger: null, running: [], finished: [] })
  })
})

describe('isJobId', () => {
  it('takes Jarvis\'s job ids and nothing that could change the path', () => {
    expect(isJobId('r1')).toBe(true)
    expect(isJobId('change-2026-11-20.3:a')).toBe(true)
    expect(isJobId('')).toBe(false)
    expect(isJobId('../approve')).toBe(false)
    expect(isJobId('a b')).toBe(false)
    expect(isJobId(7)).toBe(false)
    expect(isJobId('x'.repeat(65))).toBe(false)
  })
})
