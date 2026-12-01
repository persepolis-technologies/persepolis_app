import { generateRandomIdentity } from '@dfinity/pic';
import { ADDRESS, DAY_MS, OTHER_ADDRESS, report, RETENTION_NS, useCanister } from './support';

const alice = generateRandomIdentity();
const bob = generateRandomIdentity();
const { pic, actor } = useCanister();

describe('30 day retention', () => {
  it('keeps a worker seen inside 30 days and drops it once the window passes', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([
      report({ name: 's21', hashrateHs: 10n, bestDifficulty: 4n }),
    ]);

    await pic().advanceTime(30 * DAY_MS - 60_000);
    await pic().tick();

    expect((await actor().getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(10n);
    expect(await actor().poolStats()).toMatchObject({
      minerCount: 1n,
      activeMinerCount: 0n,
      totalHashrateHs: 0n,
    });

    await pic().advanceTime(2 * 60_000);
    await pic().tick();

    expect(await actor().getMiner(ADDRESS, 's21')).toEqual([]);
    expect(await actor().getMiners()).toEqual([]);
    expect(await actor().hashrateHistory(ADDRESS, 's21', [])).toEqual([]);
    expect(await actor().poolStats()).toMatchObject({
      minerCount: 0n,
      activeMinerCount: 0n,
      addressCount: 0n,
      totalHashrateHs: 0n,
    });
    expect(await actor().addressStats(ADDRESS)).toMatchObject({
      minerCount: 0n,
      activeMinerCount: 0n,
      totalHashrateHs: 0n,
      bestDifficulty: 0n,
    });
  });

  it('drops chart points older than 30 days while the worker keeps reporting', async () => {
    actor().setIdentity(alice);
    const submitted: { at: bigint; hashrateHs: bigint }[] = [];

    for (let day = 0; day <= 35; day++) {
      if (day > 0) await pic().advanceTime(DAY_MS);
      const result = await actor().submitReports([
        report({ name: 's21', hashrateHs: BigInt(day + 1) }),
      ]);
      if (!('ok' in result)) throw new Error('report was rejected');
      submitted.push({ at: result.ok.at, hashrateHs: BigInt(day + 1) });
    }

    const history = (await actor().hashrateHistory(ADDRESS, 's21', []))[0] ?? [];
    const newest = history.at(-1)?.at ?? 0n;
    const stillInside = submitted.filter((point) => newest - point.at <= RETENTION_NS);

    expect(history.map((point) => point.hashrateHs)).toEqual(
      stillInside.map((point) => point.hashrateHs),
    );
    expect(stillInside.length).toBeLessThan(submitted.length);
    expect(history[0]?.hashrateHs).toBeGreaterThan(1n);
    expect(history.every((point) => newest - point.at <= RETENTION_NS)).toBe(true);

    const miner = (await actor().getMiner(ADDRESS, 's21'))[0];
    expect(miner?.firstSeen).toBe(submitted[0]?.at);
    expect(miner?.lastSeen).toBe(newest);

    const fromTheBeginning = await actor().hashrateHistory(ADDRESS, 's21', [0n]);
    expect(fromTheBeginning[0]?.map((point) => point.hashrateHs)).toEqual(
      history.map((point) => point.hashrateHs),
    );
  });

  it('starts a new chart when the same caller returns after 30 days', async () => {
    actor().setIdentity(alice);
    const first = await actor().submitReports([
      report({ name: 's21', hashrateHs: 10n, bestDifficulty: 4n }),
    ]);
    if (!('ok' in first)) throw new Error('report was rejected');

    await pic().advanceTime(31 * DAY_MS);
    const second = await actor().submitReports([
      report({ name: 's21', hashrateHs: 11n, bestDifficulty: 2n }),
    ]);
    if (!('ok' in second)) throw new Error('report was rejected');

    const miner = (await actor().getMiner(ADDRESS, 's21'))[0];
    expect(miner?.firstSeen).toBe(second.ok.at);
    expect(miner?.firstSeen).not.toBe(first.ok.at);
    expect(miner?.bestDifficulty).toBe(2n);
    expect(miner?.owner.toText()).toBe(alice.getPrincipal().toText());

    const history = await actor().hashrateHistory(ADDRESS, 's21', []);
    expect(history[0]?.map((point) => point.hashrateHs)).toEqual([11n]);
  });

  it('removes a silent worker from the map when anyone submits', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([report({ name: 'old', hashrateHs: 10n })]);

    actor().setIdentity(bob);
    await actor().submitReports([
      report({ name: 'live', btcAddress: OTHER_ADDRESS, hashrateHs: 20n }),
    ]);

    await pic().advanceTime(20 * DAY_MS);
    await actor().submitReports([
      report({ name: 'live', btcAddress: OTHER_ADDRESS, hashrateHs: 21n }),
    ]);

    await pic().advanceTime(15 * DAY_MS);
    await pic().tick();
    expect(await actor().getMiner(ADDRESS, 'old')).toEqual([]);
    expect((await actor().getMiner(OTHER_ADDRESS, 'live'))[0]?.hashrateHs).toBe(21n);

    await actor().submitReports([
      report({ name: 'live', btcAddress: OTHER_ADDRESS, hashrateHs: 22n }),
    ]);

    actor().setIdentity(alice);
    const taken = await actor().submitReports([
      report({ name: 'old', hashrateHs: 12n }),
    ]);
    expect(taken).toMatchObject({ ok: { accepted: 1n } });

    const history = await actor().hashrateHistory(ADDRESS, 'old', []);
    expect(history[0]?.map((point) => point.hashrateHs)).toEqual([12n]);
    expect((await actor().poolStats()).minerCount).toBe(2n);
  });
});
