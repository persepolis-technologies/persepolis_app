import { generateRandomIdentity } from '@dfinity/pic';
import { workerAddress } from './bech32';
import { ADDRESS, DAY_MS, report, useCanister } from './support';

const { pic, actor } = useCanister();

function worker(index: number): { name: string; btcAddress: string } {
  const id = String(index).padStart(4, '0');
  return { name: `m-${id}`, btcAddress: workerAddress(index) };
}

describe('report volume', () => {
  it('stores a full 100-worker push from one caller', async () => {
    const owner = generateRandomIdentity();
    actor().setIdentity(owner);

    const reports = Array.from({ length: 100 }, (_, index) =>
      report({
        name: `rig-${String(index).padStart(3, '0')}`,
        btcAddress: ADDRESS,
        hashrateHs: BigInt(index + 1),
      }),
    );

    const submitted = await actor().submitReports(reports);
    expect(submitted).toMatchObject({ ok: { accepted: 100n } });

    const stats = await actor().poolStats();
    expect(stats.minerCount).toBe(100n);
    expect(stats.activeMinerCount).toBe(100n);
    expect(stats.addressCount).toBe(1n);
    expect(stats.totalHashrateHs).toBe(5_050n);

    const miners = await actor().getMiners();
    expect(miners.map((miner) => miner.name)).toEqual(
      reports.map((sample) => sample.name),
    );
  });

  it('takes one report from each of 1000 callers, then keeps only the last 30 days', async () => {
    const callers = Array.from({ length: 1000 }, () => generateRandomIdentity());
    let expectedHashrate = 0n;

    for (let index = 0; index < callers.length; index++) {
      const caller = callers[index];
      if (!caller) continue;
      actor().setIdentity(caller);
      const { name, btcAddress } = worker(index);
      const hashrateHs = BigInt(index + 1);
      expectedHashrate += hashrateHs;

      const submitted = await actor().submitReports([
        report({ name, btcAddress, hashrateHs, userAgent: ['public-pool'] }),
      ]);
      expect(submitted).toMatchObject({ ok: { accepted: 1n } });
    }

    const stats = await actor().poolStats();
    expect(stats.minerCount).toBe(1000n);
    expect(stats.activeMinerCount).toBe(1000n);
    expect(stats.addressCount).toBe(1000n);
    expect(stats.totalHashrateHs).toBe(expectedHashrate);

    const miners = await actor().getMiners();
    expect(miners).toHaveLength(1000);
    const byName = new Map(miners.map((miner) => [miner.name, miner]));
    expect(byName.get('m-0000')?.hashrateHs).toBe(1n);
    expect(byName.get('m-0999')?.hashrateHs).toBe(1000n);
    expect(byName.get('m-0500')?.hashrateHs).toBe(501n);
    expect(byName.get('m-0500')?.owner.toText()).toBe(
      callers[500]?.getPrincipal().toText(),
    );

    const sample = worker(500);
    const history = await actor().hashrateHistory(sample.btcAddress, sample.name, []);
    expect(history[0]?.map((point) => point.hashrateHs)).toEqual([501n]);

    await pic().advanceTime(31 * DAY_MS);
    await pic().tick();
    expect(await actor().getMiners()).toEqual([]);
    expect(await actor().poolStats()).toMatchObject({
      minerCount: 0n,
      activeMinerCount: 0n,
      addressCount: 0n,
      totalHashrateHs: 0n,
    });

    for (let index = 0; index < 50; index++) {
      const caller = callers[index];
      if (!caller) continue;
      actor().setIdentity(caller);
      const { name, btcAddress } = worker(index);
      const renewed = await actor().submitReports([
        report({ name, btcAddress, hashrateHs: 7n }),
      ]);
      expect(renewed).toMatchObject({ ok: { accepted: 1n } });
    }

    expect(await actor().poolStats()).toMatchObject({
      minerCount: 50n,
      activeMinerCount: 50n,
      addressCount: 50n,
      totalHashrateHs: 350n,
    });

    const renewedHistory = await actor().hashrateHistory(
      worker(0).btcAddress,
      'm-0000',
      [],
    );
    expect(renewedHistory[0]?.map((point) => point.hashrateHs)).toEqual([7n]);
    expect(await actor().getMiner(worker(50).btcAddress, 'm-0050')).toEqual([]);

    const stranger = generateRandomIdentity();
    actor().setIdentity(stranger);
    const taken = await actor().submitReports([
      report({ name: 'm-0100', btcAddress: worker(100).btcAddress, hashrateHs: 1n }),
    ]);
    expect(taken).toMatchObject({ ok: { accepted: 1n } });
    expect((await actor().getMiner(worker(100).btcAddress, 'm-0100'))[0]?.owner.toText()).toBe(
      stranger.getPrincipal().toText(),
    );
    expect((await actor().poolStats()).minerCount).toBe(51n);
  }, 180_000);
});
