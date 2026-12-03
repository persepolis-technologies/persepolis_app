import { generateRandomIdentity } from '@dfinity/pic';
import { ADDRESS, DAY_MS, report, RETENTION_NS, useCanister } from './support';

const alice = generateRandomIdentity();
const { pic, actor } = useCanister();

const MINUTE_NS = 60_000_000_000n;
const MINUTE_MS = 60_000;

type Point = { at: bigint; hashrateHs: bigint };

function collapseToMinutes(pushed: Point[]): Point[] {
  const kept: Point[] = [];
  for (const point of pushed) {
    const last = kept.at(-1);
    if (last && last.at / MINUTE_NS === point.at / MINUTE_NS) {
      kept[kept.length - 1] = point;
    } else {
      kept.push(point);
    }
  }
  return kept;
}

function expectAtMostOnePointPerMinute(history: Point[], pushed: Point[]) {
  const elapsed = (pushed.at(-1)?.at ?? 0n) - (pushed[0]?.at ?? 0n);
  const fullMinutes = elapsed / MINUTE_NS;
  // A 62s gap can skip a minute, so the count can sit a little under the span.
  // It cannot exceed the minutes those pushes actually touched.
  expect(BigInt(history.length)).toBeLessThanOrEqual(fullMinutes + 2n);
}

describe('chart history sampling', () => {
  async function pushSeries(gapsMs: number[]): Promise<{ pushed: Point[]; history: Point[] }> {
    actor().setIdentity(alice);
    const pushed: Point[] = [];

    for (let index = 0; index < gapsMs.length; index++) {
      const gap = gapsMs[index] ?? 0;
      if (gap > 0) await pic().advanceTime(gap);
      const hashrateHs = BigInt(index + 1);
      const result = await actor().submitReports([report({ name: 's21', hashrateHs })]);
      if (!('ok' in result)) throw new Error('report was rejected');
      pushed.push({ at: result.ok.at, hashrateHs });
    }

    const history = (await actor().hashrateHistory(ADDRESS, 's21', []))[0] ?? [];
    expect(history).toEqual(collapseToMinutes(pushed));
    expectAtMostOnePointPerMinute(history, pushed);
    return { pushed, history };
  }

  function repeated(count: number, gapMs: number): number[] {
    return Array.from({ length: count }, (_, index) => (index === 0 ? 0 : gapMs));
  }

  it('keeps about one point per minute when pushes arrive every 45s', async () => {
    const { history } = await pushSeries(repeated(20, 45_000));
    expect(history.length).toBeGreaterThan(10);
  });

  it('keeps about one point per minute when pushes arrive every 59s', async () => {
    const { history } = await pushSeries(repeated(20, 59_000));
    expect(history.length).toBeGreaterThan(10);
  });

  it('keeps about one point per minute when pushes alternate 55s and 62s', async () => {
    const gaps = Array.from({ length: 20 }, (_, index) => {
      if (index === 0) return 0;
      return index % 2 === 1 ? 55_000 : 62_000;
    });
    const { history } = await pushSeries(gaps);
    // The gap rule kept 10 points from this cadence.
    expect(history.length).toBeGreaterThan(10);
  });

  it('keeps both points when the gap is exactly 60s', async () => {
    const { pushed, history } = await pushSeries([0, MINUTE_MS]);
    expect(history).toHaveLength(2);
    expect(pushed[1]!.at - pushed[0]!.at).toBe(MINUTE_NS);
  });

  it('replaces inside the current minute and appends when a shorter gap crosses the next one', async () => {
    actor().setIdentity(alice);
    const first = await actor().submitReports([report({ name: 's21', hashrateHs: 1n })]);
    if (!('ok' in first)) throw new Error('report was rejected');

    const intoMinuteMs = Number((first.ok.at / 1_000_000n) % BigInt(MINUTE_MS));
    const remainMs = intoMinuteMs === 0 ? MINUTE_MS : MINUTE_MS - intoMinuteMs;

    let replacedAt = first.ok.at;
    if (remainMs > 1 && remainMs < MINUTE_MS) {
      await pic().advanceTime(1);
      const replaced = await actor().submitReports([report({ name: 's21', hashrateHs: 2n })]);
      if (!('ok' in replaced)) throw new Error('report was rejected');
      replacedAt = replaced.ok.at;
      const collapsed = (await actor().hashrateHistory(ADDRESS, 's21', []))[0] ?? [];
      expect(collapsed).toEqual([{ at: replacedAt, hashrateHs: 2n }]);
    }

    const ageMs = Number((replacedAt / 1_000_000n) % BigInt(MINUTE_MS));
    const crossMs = ageMs === 0 ? 1 : MINUTE_MS - ageMs;
    expect(crossMs).toBeLessThan(MINUTE_MS);
    await pic().advanceTime(crossMs);

    const next = await actor().submitReports([report({ name: 's21', hashrateHs: 3n })]);
    if (!('ok' in next)) throw new Error('report was rejected');
    expect(next.ok.at - replacedAt).toBeLessThan(MINUTE_NS);

    const history = (await actor().hashrateHistory(ADDRESS, 's21', []))[0] ?? [];
    expect(history.map((point) => point.hashrateHs)).toEqual(
      remainMs > 1 && remainMs < MINUTE_MS ? [2n, 3n] : [1n, 3n],
    );
    expect(history[1]!.at - history[0]!.at).toBeLessThan(MINUTE_NS);
  });

  it('keeps a point aged exactly 30 days and drops it on the next minute', async () => {
    actor().setIdentity(alice);
    const first = await actor().submitReports([report({ name: 's21', hashrateHs: 1n })]);
    if (!('ok' in first)) throw new Error('report was rejected');

    await pic().advanceTime(30 * DAY_MS);
    const second = await actor().submitReports([report({ name: 's21', hashrateHs: 2n })]);
    if (!('ok' in second)) throw new Error('report was rejected');
    expect(second.ok.at - first.ok.at).toBe(RETENTION_NS);

    const atTheBoundary = (await actor().hashrateHistory(ADDRESS, 's21', []))[0] ?? [];
    expect(atTheBoundary).toEqual([
      { at: first.ok.at, hashrateHs: 1n },
      { at: second.ok.at, hashrateHs: 2n },
    ]);

    await pic().advanceTime(MINUTE_MS);
    const third = await actor().submitReports([report({ name: 's21', hashrateHs: 3n })]);
    if (!('ok' in third)) throw new Error('report was rejected');

    const after = (await actor().hashrateHistory(ADDRESS, 's21', []))[0] ?? [];
    expect(after).toEqual([
      { at: second.ok.at, hashrateHs: 2n },
      { at: third.ok.at, hashrateHs: 3n },
    ]);
  });
});
