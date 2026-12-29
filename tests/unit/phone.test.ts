import { describe, expect, it } from 'vitest'
import { MAX_WORKOUTS, parseDeviceReport, parseHealthDaily } from '../../server/sources/phone.mjs'
import { createMockSource } from '../../server/sources/mock.mjs'
import { createApi } from '../../server/app.mjs'
import { callApi } from './helpers'

const ACTION_HEADER = { 'x-home-lab': '1' }
const AT = '2026-12-21T07:00:00-08:00'
const RUN = { id: 'A1B2-C3', type: 'running', start: AT, end: '2026-12-21T07:30:00-08:00', minutes: 30, kcal: 300, distance_m: 5013 }

describe('parseDeviceReport', () => {
  it('takes Focus, battery or both', () => {
    expect(parseDeviceReport({ focus: { on: true, name: ' Sleep ', at: AT } })).toEqual({ focus: { on: true, name: 'Sleep', at: AT } })
    expect(parseDeviceReport({ battery: { level: 80, charging: true } })).toEqual({ battery: { level: 80, charging: true } })
    expect(parseDeviceReport({ focus: { on: false }, battery: { level: 5, charging: false, at: AT } })).toEqual({
      focus: { on: false },
      battery: { level: 5, charging: false, at: AT },
    })
  })

  it('refuses an empty or wrong report', () => {
    expect(parseDeviceReport({})).toBeNull()
    expect(parseDeviceReport({ focus: { on: 'yes' } })).toBeNull()
    expect(parseDeviceReport({ battery: { level: 120, charging: true } })).toBeNull()
    expect(parseDeviceReport({ battery: { level: 50 } })).toBeNull()
  })
})

describe('parseHealthDaily', () => {
  it('keeps days and workouts', () => {
    const day = { date: '2026-12-21', steps: 8000, active_kcal: 420, resting_hr: 55, hrv_ms: 61.2, weight_kg: 70 }
    expect(parseHealthDaily({ days: [day], workouts: [RUN] })).toEqual({ days: [day], workouts: [RUN] })
    expect(parseHealthDaily({ workouts: [RUN] })).toEqual({ days: [], workouts: [RUN] })
  })

  it('refuses an empty send, a bad entry or too many', () => {
    expect(parseHealthDaily({ days: [], workouts: [] })).toBeNull()
    expect(parseHealthDaily({ days: [{ date: 'today', steps: 1 }] })).toBeNull()
    expect(parseHealthDaily({ days: [{ date: '2026-12-21', resting_hr: 900 }] })).toBeNull()
    expect(parseHealthDaily({ workouts: [{ ...RUN, type: 'Run!' }] })).toBeNull()
    expect(parseHealthDaily({ workouts: Array(MAX_WORKOUTS + 1).fill(RUN) })).toBeNull()
  })
})

describe('POST /api/jarvis/device and /api/jarvis/health/daily', () => {
  it('need the page header and a real report, then pass it on', async () => {
    const api = createApi(createMockSource())
    const focus = JSON.stringify({ focus: { on: true } })
    expect((await callApi(api, 'POST', '/api/jarvis/device', {}, focus)).statusCode).toBe(403)
    expect((await callApi(api, 'POST', '/api/jarvis/device', ACTION_HEADER, '{}')).statusCode).toBe(400)
    expect((await callApi(api, 'POST', '/api/jarvis/device', ACTION_HEADER, focus)).json()).toEqual({ ok: true, message: 'Sent' })
    const health = JSON.stringify({ days: [{ date: '2026-12-21', steps: 10 }], workouts: [RUN] })
    expect((await callApi(api, 'POST', '/api/jarvis/health/daily', {}, health)).statusCode).toBe(403)
    expect((await callApi(api, 'POST', '/api/jarvis/health/daily', ACTION_HEADER, '{"days": []}')).statusCode).toBe(400)
    expect((await callApi(api, 'POST', '/api/jarvis/health/daily', ACTION_HEADER, health)).json()).toEqual({ ok: true, message: 'Sent' })
  })
})
