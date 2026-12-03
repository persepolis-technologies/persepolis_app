import { generateRandomIdentity } from '@dfinity/pic';
import { ADDRESS, GENESIS_NS, report, useCanister } from './support';

const alice = generateRandomIdentity();
const bob = generateRandomIdentity();
const { actor } = useCanister();

describe('submit reports', () => {
  it('rejects an anonymous push', async () => {
    const result = await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n }),
    ]);

    expect(result).toEqual({ err: { anonymous: null } });
  });

  it('rejects an empty batch field and writes nothing', async () => {
    actor().setIdentity(alice);

    const emptyName = await actor().submitReports([
      report({ name: 's21', hashrateHs: 10n }),
      report({ name: '', hashrateHs: 1n }),
    ]);
    expect(emptyName).toEqual({
      err: { invalidReport: { index: 1n, problem: { emptyName: null } } },
    });

    const emptyAddress = await actor().submitReports([
      report({ name: 's21', btcAddress: '', hashrateHs: 1n }),
    ]);
    expect(emptyAddress).toEqual({
      err: { invalidReport: { index: 0n, problem: { emptyAddress: null } } },
    });

    expect(await actor().getMiners()).toEqual([]);
  });

  it('rejects fields that exceed the public-pool limits', async () => {
    actor().setIdentity(alice);
    const tooLong = 'x'.repeat(129);

    const cases = [
      report({ name: 'n'.repeat(65), hashrateHs: 1n }),
      report({ name: 's21', btcAddress: 'b'.repeat(129), hashrateHs: 1n }),
      report({ name: 's21', hashrateHs: 10_000_000_000_000_000_001n }),
      report({ name: 's21', hashrateHs: 1n, userAgent: [tooLong] }),
      report({ name: 's21', hashrateHs: 1n, sessionId: ['s'.repeat(33)] }),
    ];

    const problems = [
      { nameTooLong: null },
      { addressTooLong: null },
      { hashrateTooHigh: null },
      { userAgentTooLong: null },
      { sessionTooLong: null },
    ];

    for (const [index, sample] of cases.entries()) {
      const result = await actor().submitReports([sample]);
      expect(result).toEqual({
        err: { invalidReport: { index: 0n, problem: problems[index] } },
      });
    }

    expect(await actor().getMiners()).toEqual([]);
  });

  it('accepts a report on the hashrate and name limits', async () => {
    actor().setIdentity(alice);

    const result = await actor().submitReports([
      report({
        name: 'n'.repeat(64),
        btcAddress: ADDRESS,
        hashrateHs: 10_000_000_000_000_000_000n,
        userAgent: ['u'.repeat(128)],
        sessionId: ['s'.repeat(32)],
      }),
    ]);

    expect(result).toMatchObject({ ok: { accepted: 1n } });
    const miner = await actor().getMiner(ADDRESS, 'n'.repeat(64));
    expect(miner[0]?.hashrateHs).toBe(10_000_000_000_000_000_000n);
    expect(miner[0]?.userAgent).toEqual(['u'.repeat(128)]);
  });

  it('rejects a batch larger than 100 and writes nothing', async () => {
    actor().setIdentity(alice);
    const reports = Array.from({ length: 101 }, (_, index) =>
      report({ name: `m${index}`, hashrateHs: 1n }),
    );

    expect(await actor().submitReports(reports)).toEqual({
      err: { tooManyReports: null },
    });
    expect(await actor().getMiners()).toEqual([]);
  });

  it('keeps optional fields already stored when a later push omits them', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([
      report({
        name: 's21',
        hashrateHs: 10n,
        userAgent: ['Antminer S21'],
        sessionId: ['sess0001'],
        sessionStartedAt: [GENESIS_NS],
      }),
    ]);

    await actor().submitReports([
      report({
        name: 's21',
        hashrateHs: 11n,
        userAgent: [],
        sessionId: [''],
        sessionStartedAt: [],
      }),
    ]);

    const kept = (await actor().getMiner(ADDRESS, 's21'))[0];
    expect(kept?.userAgent).toEqual(['Antminer S21']);
    expect(kept?.sessionId).toEqual(['sess0001']);
    expect(kept?.sessionStartedAt).toEqual([GENESIS_NS]);
    expect(kept?.hashrateHs).toBe(11n);

    await actor().submitReports([
      report({
        name: 's21',
        hashrateHs: 12n,
        userAgent: ['Bitaxe'],
        sessionId: ['next'],
        sessionStartedAt: [GENESIS_NS + 1n],
      }),
    ]);

    const replaced = (await actor().getMiner(ADDRESS, 's21'))[0];
    expect(replaced?.userAgent).toEqual(['Bitaxe']);
    expect(replaced?.sessionId).toEqual(['next']);
    expect(replaced?.sessionStartedAt).toEqual([GENESIS_NS + 1n]);
  });

  it('refuses another caller and does not apply the rest of that batch', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([report({ name: 's21', hashrateHs: 10n })]);

    actor().setIdentity(bob);
    const result = await actor().submitReports([
      report({ name: 'bitaxe', hashrateHs: 3n }),
      report({ name: 's21', hashrateHs: 99n }),
    ]);

    expect(result).toEqual({ err: { notOwner: { index: 1n } } });
    expect(await actor().getMiner(ADDRESS, 'bitaxe')).toEqual([]);
    expect((await actor().getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(10n);
    expect((await actor().getMiner(ADDRESS, 's21'))[0]?.owner.toText()).toBe(
      alice.getPrincipal().toText(),
    );
  });
});
