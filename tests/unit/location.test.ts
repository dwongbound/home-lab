import { describe, expect, it } from 'vitest'
import { MAX_FIXES, parseEvent, parseFix, parseLocation, toPlace } from '../../server/sources/location.mjs'
import { createMockSource } from '../../server/sources/mock.mjs'
import { createApi } from '../../server/app.mjs'
import { callApi } from './helpers'

const ACTION_HEADER = { 'x-home-lab': '1' }
const FIX = { lat: 34.05, lon: -118.44, accuracy: 12, at: '2026-12-20T17:40:00-08:00', speed: 0, activity: 'automotive' }

describe('parseFix', () => {
  it('keeps a full fix and drops odd extras', () => {
    expect(parseFix(FIX)).toEqual(FIX)
    expect(parseFix({ lat: 1, lon: 2, accuracy: -3, at: 'soon', activity: 'Driving fast!', extra: 1 })).toEqual({ lat: 1, lon: 2 })
  })

  it('needs lat and lon in range', () => {
    expect(parseFix({ lon: 2 })).toBeNull()
    expect(parseFix({ lat: 91, lon: 2 })).toBeNull()
    expect(parseFix({ lat: 1, lon: '2' })).toBeNull()
  })
})

describe('parseEvent', () => {
  it('takes arrive or leave for a lowercased place', () => {
    expect(parseEvent({ type: 'arrive', place: ' Home ', at: '2026-12-20T17:40:00Z' })).toEqual({ type: 'arrive', place: 'home', at: '2026-12-20T17:40:00Z' })
    expect(parseEvent({ type: 'enter', place: 'home' })).toBeNull()
    expect(parseEvent({ type: 'leave', place: '<home>' })).toBeNull()
  })
})

describe('parseLocation', () => {
  it('takes a batch of events and a stop', () => {
    const events = [{ type: 'leave', place: 'Home', at: '2026-12-20T17:40:00-08:00' }, { type: 'arrive', place: 'home' }]
    expect(parseLocation({ events })).toEqual({
      fixes: [],
      events: [{ type: 'leave', place: 'home', at: '2026-12-20T17:40:00-08:00' }, { type: 'arrive', place: 'home' }],
    })
    expect(parseLocation({ events: [{ type: 'nope', place: 'home' }] })).toBeNull()
    expect(parseLocation({ events: 'home' })).toBeNull()
    expect(parseLocation({ events: [] })).toBeNull()
    expect(parseLocation({ stopped: { at: '2026-12-20T17:40:00-08:00' } })).toEqual({ fixes: [], stopped: { at: '2026-12-20T17:40:00-08:00' } })
    expect(parseLocation({ stopped: {} })).toEqual({ fixes: [], stopped: {} })
    expect(parseLocation({ stopped: true })).toBeNull()
  })

  it('takes fixes, an event, or both, and a single unwrapped fix', () => {
    expect(parseLocation({ fixes: [FIX] })).toEqual({ fixes: [FIX] })
    expect(parseLocation({ event: { type: 'leave', place: 'home' } })).toEqual({ fixes: [], event: { type: 'leave', place: 'home' } })
    expect(parseLocation(FIX)).toEqual({ fixes: [FIX] })
  })

  it('refuses an empty send, a bad fix in the batch, or too many', () => {
    expect(parseLocation({})).toBeNull()
    expect(parseLocation({ fixes: [FIX, { lat: 1 }] })).toBeNull()
    expect(parseLocation({ fixes: [FIX], event: { type: 'nope' } })).toBeNull()
    expect(parseLocation({ fixes: Array(MAX_FIXES + 1).fill(FIX) })).toBeNull()
  })
})

describe('toPlace', () => {
  it('reads a Home Assistant zone as a place to watch', () => {
    expect(toPlace({ entity_id: 'zone.home', attributes: { latitude: 34, longitude: -118, radius: 100 } })).toEqual({ name: 'home', lat: 34, lon: -118, radius: 100 })
    expect(toPlace({ entity_id: 'zone.work_office', attributes: { latitude: 34, longitude: -118 } })).toEqual({ name: 'work office', lat: 34, lon: -118, radius: 100 })
    expect(toPlace({ entity_id: 'zone.spot', attributes: { latitude: 34, longitude: -118, passive: true } })).toBeNull()
    expect(toPlace({ entity_id: 'light.home', attributes: { latitude: 34, longitude: -118 } })).toBeNull()
  })
})

describe('POST /api/jarvis/location', () => {
  it('needs the page header and a real fix or event, then passes it on', async () => {
    const api = createApi(createMockSource())
    expect((await callApi(api, 'POST', '/api/jarvis/location', {}, JSON.stringify({ fixes: [FIX] }))).statusCode).toBe(403)
    expect((await callApi(api, 'POST', '/api/jarvis/location', ACTION_HEADER, JSON.stringify({ fixes: [{ lat: 1 }] }))).statusCode).toBe(400)
    expect((await callApi(api, 'POST', '/api/jarvis/location', ACTION_HEADER, JSON.stringify({ fixes: [FIX] }))).json()).toEqual({ ok: true, message: 'Sent' })
  })

  it('shows the places to watch in the snapshot', async () => {
    const api = createApi(createMockSource())
    const places = (await callApi(api, 'GET', '/api/snapshot')).json().home.places
    expect(places.map((p: { name: string }) => p.name)).toEqual(['home'])
  })
})
