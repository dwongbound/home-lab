import { describe, expect, it } from 'vitest'
import { parseLocalUsage } from '../../server/sources/local-usage.mjs'
import { createMockSource } from '../../server/sources/mock.mjs'

describe('parseLocalUsage', () => {
  it("renames Jarvis's answer, most tokens first and days oldest first", () => {
    const usage = parseLocalUsage({
      model: ' ornith-1.5:9b ', tokens_per_sec: 38.44,
      today: [{ kind: 'chat', calls: 3, tokens: 9000, saved_usd: -1 }, { kind: ' lookout ', calls: 31.4, tokens: 186000, saved_usd: 0.237 }, { kind: '', calls: 1 }, { kind: 'bad', calls: 'x' }],
      days: [{ date: '2026-11-30', calls: 47 }, { date: '2026-11-29', calls: 52, tokens: 280000, saved_usd: 0.31 }, { date: 'yesterday', calls: 1 }],
    })
    expect(usage).toEqual({
      model: 'ornith-1.5:9b', tokensPerSec: 38.4,
      today: [{ kind: 'lookout', calls: 31, tokens: 186000, savedUsd: 0.24 }, { kind: 'chat', calls: 3, tokens: 9000, savedUsd: null }],
      days: [{ date: '2026-11-29', calls: 52, tokens: 280000, savedUsd: 0.31, kinds: [] }, { date: '2026-11-30', calls: 47, tokens: null, savedUsd: null, kinds: [] }],
    })
  })

  it('keeps the last seven days and is null without a day list', () => {
    const days = Array.from({ length: 9 }, (_, i) => ({ date: `2026-11-1${i}`, calls: i }))
    expect(parseLocalUsage({ days })?.days.map((d) => d.date)[0]).toBe('2026-11-12')
    expect(parseLocalUsage({ days })?.tokensPerSec).toBeNull()
    expect(parseLocalUsage(null)).toBeNull()
    expect(parseLocalUsage({ today: [] })).toBeNull()
  })

  it('gives each day its own breakdown by kind, most tokens first, with savedUsd', () => {
    const usage = parseLocalUsage({
      days: [{ date: '2026-12-03', calls: 10, kinds: [{ kind: 'chat', calls: 2, tokens: 900 }, { kind: 'lookout', calls: 8, tokens: 40000, saved_usd: 0.05 }, { kind: 'memory' }] }],
    })
    expect(usage?.days[0].kinds).toEqual([
      { kind: 'lookout', calls: 8, tokens: 40000, savedUsd: 0.05 },
      { kind: 'chat', calls: 2, tokens: 900, savedUsd: null },
    ])
  })

  it('is in the sample snapshot with seven days', async () => {
    const snapshot = await createMockSource().snapshot()
    expect(snapshot.localUsage?.days.length).toBe(7)
    expect(snapshot.localUsage?.days.every((day) => day.kinds.length > 0)).toBe(true)
    expect(snapshot.localUsage?.model).toBe('ornith-1.5:9b')
    expect(snapshot.localUsage?.days.every((day) => typeof day.savedUsd === 'number')).toBe(true)
  })
})
