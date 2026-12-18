import { generateRandomIdentity } from '@dfinity/pic';
import { ADDRESS, OTHER_ADDRESS, report, useCanister } from './support';

const alice = generateRandomIdentity();
const { pic, actor } = useCanister();

describe('pool queries', () => {
  it('sums live hashrate across miners and addresses', async () => {
    actor().setIdentity(alice);
    const s21 = 120_000_000_000_000n;
    const bitaxe = 1_000_000_000_000n;

    const submitted = await actor().submitReports([
      report({ name: 's21', hashrateHs: s21, bestDifficulty: 5_000_000n }),
      report({
        name: 'bitaxe',
        btcAddress: OTHER_ADDRESS,
        hashrateHs: bitaxe,
        bestDifficulty: 20_000n,
        userAgent: ['Bitaxe Gamma'],
      }),
    ]);

    expect(submitted).toMatchObject({ ok: { accepted: 2n } });

    const stats = await actor().poolStats();
    expect(stats.minerCount).toBe(2n);
    expect(stats.activeMinerCount).toBe(2n);
    expect(stats.addressCount).toBe(2n);
    expect(stats.totalHashrateHs).toBe(s21 + bitaxe);

    const address = await actor().addressStats(ADDRESS);
    expect(address.minerCount).toBe(1n);
    expect(address.totalHashrateHs).toBe(s21);
    expect(address.bestDifficulty).toBe(5_000_000n);

    const other = await actor().addressStats('bc1qnobody');
    expect(other.minerCount).toBe(0n);
    expect(other.totalHashrateHs).toBe(0n);
    expect(other.bestDifficulty).toBe(0n);
  });

  it('lists miners by address, then by name', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([
      report({ name: 'b', btcAddress: OTHER_ADDRESS, hashrateHs: 1n }),
      report({ name: 'b', hashrateHs: 1n }),
      report({ name: 'a', hashrateHs: 1n }),
    ]);

    const miners = await actor().getMiners();
    expect(miners.map((miner) => [miner.btcAddress, miner.name])).toEqual([
      [ADDRESS, 'a'],
      [ADDRESS, 'b'],
      [OTHER_ADDRESS, 'b'],
    ]);
    expect(await actor().getMiner(ADDRESS, 'missing')).toEqual([]);
    expect(await actor().hashrateHistory(ADDRESS, 'missing', [])).toEqual([]);
  });

  it('counts every session behind one name', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([
      report({ name: 'cgminer', hashrateHs: 6_000_000_000_000n, deviceCount: [3n] }),
    ]);

    const miner = (await actor().getMiner(ADDRESS, 'cgminer'))[0];
    expect(miner?.deviceCount).toBe(3n);
    expect((await actor().poolStats()).activeMinerCount).toBe(3n);
    expect((await actor().addressStats(ADDRESS)).minerCount).toBe(3n);

    const missing = await actor().submitReports([
      report({ name: 'cgminer', hashrateHs: 1n }),
    ]);
    expect(missing).toMatchObject({ ok: { accepted: 1n } });
    expect((await actor().getMiner(ADDRESS, 'cgminer'))[0]?.deviceCount).toBe(1n);

    expect(await actor().submitReports([
      report({ name: 'cgminer', hashrateHs: 1n, deviceCount: [0n] }),
    ])).toMatchObject({ ok: { accepted: 1n } });
    expect((await actor().getMiner(ADDRESS, 'cgminer'))[0]?.deviceCount).toBe(1n);
  });

  it('keeps the highest difficulty seen for a worker', async () => {
    actor().setIdentity(alice);

    await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n, bestDifficulty: 100n }),
    ]);
    await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n, bestDifficulty: 40n }),
    ]);
    await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n, bestDifficulty: 250n }),
    ]);

    const miner = await actor().getMiner(ADDRESS, 's21');
    expect(miner).toEqual([
      expect.objectContaining({ bestDifficulty: 250n, active: true }),
    ]);
  });

  it('keeps one point per minute, then the next minute', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([report({ name: 's21', hashrateHs: 10n })]);
    await actor().submitReports([report({ name: 's21', hashrateHs: 12n })]);

    const collapsed = await actor().hashrateHistory(ADDRESS, 's21', []);
    expect(collapsed[0]).toHaveLength(1);
    expect(collapsed[0]?.[0]?.hashrateHs).toBe(12n);

    await pic().advanceTime(61_000);
    await actor().submitReports([report({ name: 's21', hashrateHs: 15n })]);

    const history = await actor().hashrateHistory(ADDRESS, 's21', []);
    expect(history[0]?.map((point) => point.hashrateHs)).toEqual([12n, 15n]);
    const first = history[0]?.[0]?.at ?? 0n;
    const second = history[0]?.[1]?.at ?? 0n;
    expect(second > first).toBe(true);

    const recent = await actor().hashrateHistory(ADDRESS, 's21', [second]);
    expect(recent[0]?.map((point) => point.hashrateHs)).toEqual([15n]);
  });

  it('leaves a silent miner out of the live total but still stored', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([
      report({
        name: 's21',
        hashrateHs: 50_000_000_000_000n,
        bestDifficulty: 5n,
      }),
    ]);
    await pic().advanceTime(181_000);
    await actor().submitReports([
      report({
        name: 'bitaxe',
        hashrateHs: 1_000_000_000_000n,
        bestDifficulty: 9n,
      }),
    ]);
    await pic().tick();

    const stats = await actor().poolStats();
    expect(stats.minerCount).toBe(2n);
    expect(stats.activeMinerCount).toBe(1n);
    expect(stats.totalHashrateHs).toBe(1_000_000_000_000n);

    const address = await actor().addressStats(ADDRESS);
    expect(address.minerCount).toBe(2n);
    expect(address.activeMinerCount).toBe(1n);
    expect(address.totalHashrateHs).toBe(1_000_000_000_000n);
    expect(address.bestDifficulty).toBe(9n);

    const silent = await actor().getMiner(ADDRESS, 's21');
    expect(silent[0]?.active).toBe(false);
    expect(silent[0]?.hashrateHs).toBe(50_000_000_000_000n);
  });
});
