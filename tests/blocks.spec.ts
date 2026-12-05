import { generateRandomIdentity } from '@dfinity/pic';
import { ADDRESS, OTHER_ADDRESS, foundBlock, report, setupCanister, useCanister } from './support';

const alice = generateRandomIdentity();
const bob = generateRandomIdentity();
const { actor } = useCanister();

describe('found blocks', () => {
  it('rejects an anonymous or empty push and writes nothing', async () => {
    expect(await actor().submitBlocks([foundBlock({ name: 'bitaxe', height: 900_000n })])).toEqual({
      err: { anonymous: null },
    });

    actor().setIdentity(alice);
    expect(await actor().submitBlocks([])).toEqual({ err: { emptyBatch: null } });
    expect(await actor().getBlocks()).toEqual([]);
  });

  it('rejects a block until that address has a miner, then keeps the first record', async () => {
    actor().setIdentity(alice);
    const block = foundBlock({ name: 'bitaxe', height: 900_000n, sessionId: ['aaaa1111'] });

    expect(await actor().submitBlocks([block])).toEqual({
      err: { unknownAddress: { index: 0n } },
    });

    await actor().submitReports([report({ name: 'bitaxe', hashrateHs: 1n })]);
    const stored = await actor().submitBlocks([block]);
    expect(stored).toMatchObject({ ok: { accepted: 1n } });
    const foundAt = (await actor().getBlocks())[0]?.foundAt;

    const again = await actor().submitBlocks([
      foundBlock({ name: 'bitaxe', height: 900_000n, sessionId: ['bbbb2222'] }),
    ]);
    expect(again).toMatchObject({ ok: { accepted: 1n } });

    expect(await actor().getBlocks()).toEqual([
      {
        btcAddress: ADDRESS,
        name: 'bitaxe',
        height: 900_000n,
        sessionId: ['aaaa1111'],
        foundAt,
      },
    ]);
  });

  it('rejects a different address at a stored height and leaves the batch unwritten', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([
      report({ name: 'bitaxe', hashrateHs: 1n }),
      report({ name: 'nano', btcAddress: OTHER_ADDRESS, hashrateHs: 1n }),
    ]);
    await actor().submitBlocks([foundBlock({ name: 'bitaxe', height: 900_000n })]);

    const conflict = await actor().submitBlocks([
      foundBlock({ name: 'nano', btcAddress: OTHER_ADDRESS, height: 900_001n }),
      foundBlock({ name: 'nano', btcAddress: OTHER_ADDRESS, height: 900_000n }),
    ]);
    expect(conflict).toEqual({ err: { blockConflict: { index: 1n } } });
    expect(await actor().getBlocks()).toEqual([
      expect.objectContaining({ height: 900_000n, name: 'bitaxe' }),
    ]);
  });

  it('replaces the stored name when the same address sends a new one', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([
      report({ name: 'worker', hashrateHs: 1n }),
      report({ name: 'cgminer', hashrateHs: 1n }),
    ]);
    await actor().submitBlocks([foundBlock({ name: 'worker', height: 900_000n, sessionId: ['aaaa1111'] })]);
    const foundAt = (await actor().getBlocks())[0]?.foundAt;

    const updated = await actor().submitBlocks([
      foundBlock({ name: 'cgminer', height: 900_000n, sessionId: ['bbbb2222'] }),
    ]);
    expect(updated).toMatchObject({ ok: { accepted: 1n } });
    expect(await actor().getBlocks()).toEqual([
      {
        btcAddress: ADDRESS,
        name: 'cgminer',
        height: 900_000n,
        sessionId: ['bbbb2222'],
        foundAt,
      },
    ]);
  });

  it('rejects another principal, a bad height, and a repeated height', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([report({ name: 'bitaxe', hashrateHs: 1n })]);

    actor().setIdentity(bob);
    expect(
      await actor().submitBlocks([foundBlock({ name: 'bitaxe', height: 900_000n })]),
    ).toEqual({ err: { notOwner: { index: 0n } } });

    actor().setIdentity(alice);
    expect(await actor().submitBlocks([foundBlock({ name: 'bitaxe', height: 0n })])).toEqual({
      err: { invalidBlock: { index: 0n, problem: { heightTooLow: null } } },
    });
    expect(
      await actor().submitBlocks([foundBlock({ name: 'bitaxe', height: 10_000_001n })]),
    ).toEqual({
      err: { invalidBlock: { index: 0n, problem: { heightTooHigh: null } } },
    });
    expect(
      await actor().submitBlocks([
        foundBlock({ name: 'bitaxe', height: 900_000n }),
        foundBlock({ name: 'bitaxe', height: 900_000n }),
      ]),
    ).toEqual({
      err: { invalidBlock: { index: 1n, problem: { duplicateBlock: null } } },
    });
    expect(await actor().getBlocks()).toEqual([]);
  });

  it('lists newest heights first and filters by address', async () => {
    actor().setIdentity(alice);
    await actor().submitReports([
      report({ name: 'bitaxe', hashrateHs: 1n }),
      report({ name: 'nano', btcAddress: OTHER_ADDRESS, hashrateHs: 1n }),
    ]);
    await actor().submitBlocks([
      foundBlock({ name: 'bitaxe', height: 800_000n }),
      foundBlock({ name: 'nano', btcAddress: OTHER_ADDRESS, height: 900_000n }),
    ]);

    const heights = (await actor().getBlocks()).map((block) => block.height);
    expect(heights).toEqual([900_000n, 800_000n]);
    expect(await actor().getBlocksByAddress(ADDRESS.toUpperCase())).toEqual([
      expect.objectContaining({ btcAddress: ADDRESS, height: 800_000n }),
    ]);
    expect(await actor().getBlocksByAddress(OTHER_ADDRESS)).toEqual([
      expect.objectContaining({ btcAddress: OTHER_ADDRESS, name: 'nano' }),
    ]);
  });

  it('keeps the block after the miner is removed', async () => {
    const owner = generateRandomIdentity();
    const { pic, actor: installed } = await setupCanister(owner.getPrincipal());
    try {
      installed.setIdentity(alice);
      await installed.submitReports([report({ name: 'bitaxe', hashrateHs: 1n })]);
      await installed.submitBlocks([foundBlock({ name: 'bitaxe', height: 900_000n })]);

      installed.setIdentity(owner);
      expect(await installed.removeMiner(ADDRESS, 'bitaxe', 'left the pool')).toEqual({ ok: null });
      expect(await installed.getMiners()).toEqual([]);
      expect(await installed.getBlocks()).toEqual([
        expect.objectContaining({ height: 900_000n, name: 'bitaxe', btcAddress: ADDRESS }),
      ]);
    } finally {
      await pic.tearDown();
    }
  });
});
