import { generateRandomIdentity } from '@dfinity/pic';
import {
  ADDRESS,
  GENESIS_NS,
  MAX_DIFFICULTY,
  P2PKH_ADDRESS,
  P2SH_ADDRESS,
  SESSION_SKEW_NS,
  TAPROOT_ADDRESS,
  report,
  useCanister,
} from './support';

const alice = generateRandomIdentity();
const { actor } = useCanister();

const TESTNET_ADDRESS = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';

describe('submitReports validation', () => {
  beforeEach(() => {
    actor().setIdentity(alice);
  });

  it('rejects an empty batch and leaves stored miners alone', async () => {
    const stored = await actor().submitReports([
      report({ name: 's21', hashrateHs: 10n }),
    ]);
    expect(stored).toMatchObject({ ok: { accepted: 1n } });

    expect(await actor().submitReports([])).toEqual({ err: { emptyBatch: null } });
    expect((await actor().getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(10n);
  });

  it('rejects a best difficulty agent-js cannot decode, and returns the cap', async () => {
    const huge = await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n, bestDifficulty: 2n ** 100000n }),
    ]);
    expect(huge).toEqual({
      err: { invalidReport: { index: 0n, problem: { difficultyTooHigh: null } } },
    });
    expect(await actor().getMiners()).toEqual([]);

    const over = await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n, bestDifficulty: MAX_DIFFICULTY + 1n }),
    ]);
    expect(over).toEqual({
      err: { invalidReport: { index: 0n, problem: { difficultyTooHigh: null } } },
    });

    const capped = await actor().submitReports([
      report({ name: 's21', hashrateHs: 4n, bestDifficulty: MAX_DIFFICULTY }),
    ]);
    expect(capped).toMatchObject({ ok: { accepted: 1n } });

    const miners = await actor().getMiners();
    expect(miners).toHaveLength(1);
    expect(miners[0]?.bestDifficulty).toBe(MAX_DIFFICULTY);
    expect(miners[0]?.hashrateHs).toBe(4n);
  });

  it('folds bech32 case into one miner and checks mainnet address shapes', async () => {
    const upper = await actor().submitReports([
      report({
        name: 's21',
        btcAddress: ADDRESS.toUpperCase(),
        hashrateHs: 3n,
        bestDifficulty: 20n,
      }),
    ]);
    expect(upper).toMatchObject({ ok: { accepted: 1n } });

    const stored = (await actor().getMiner(ADDRESS, 's21'))[0];
    expect(stored?.btcAddress).toBe(ADDRESS);
    expect(stored?.hashrateHs).toBe(3n);
    expect((await actor().getMiner(ADDRESS.toUpperCase(), 's21'))[0]?.hashrateHs).toBe(3n);
    expect((await actor().addressStats(ADDRESS.toUpperCase())).minerCount).toBe(1n);

    const again = await actor().submitReports([
      report({ name: 's21', btcAddress: ADDRESS, hashrateHs: 4n }),
    ]);
    expect(again).toMatchObject({ ok: { accepted: 1n } });
    expect(await actor().getMiners()).toHaveLength(1);
    expect((await actor().getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(4n);

    const shapes = [
      report({ name: 'taproot', btcAddress: TAPROOT_ADDRESS, hashrateHs: 1n }),
      report({ name: 'pkh', btcAddress: P2PKH_ADDRESS, hashrateHs: 1n }),
      report({ name: 'sh', btcAddress: P2SH_ADDRESS, hashrateHs: 1n }),
    ];
    expect(await actor().submitReports(shapes)).toMatchObject({ ok: { accepted: 3n } });
    expect((await actor().getMiner(TAPROOT_ADDRESS, 'taproot'))[0]?.btcAddress).toBe(
      TAPROOT_ADDRESS,
    );
    expect((await actor().getMiner(P2PKH_ADDRESS, 'pkh'))[0]?.btcAddress).toBe(P2PKH_ADDRESS);
    expect((await actor().getMiner(P2PKH_ADDRESS.toLowerCase(), 'pkh'))).toEqual([]);

    const rejected = [
      ADDRESS.slice(0, -1) + (ADDRESS.endsWith('3') ? '4' : '3'),
      'Bc1q' + ADDRESS.slice(4),
      TESTNET_ADDRESS,
      'not-an-address',
      P2PKH_ADDRESS.slice(0, -1) + 'b',
    ];
    for (const btcAddress of rejected) {
      const result = await actor().submitReports([
        report({ name: 'nope', btcAddress, hashrateHs: 1n }),
      ]);
      expect(result).toEqual({
        err: { invalidReport: { index: 0n, problem: { invalidAddress: null } } },
      });
    }
    expect(await actor().getMiner(ADDRESS, 'nope')).toEqual([]);
  });

  it('rejects control characters and markup in name, user agent, and session id', async () => {
    const cases: { sample: ReturnType<typeof report>; problem: string }[] = [
      { sample: report({ name: '\0\n<script>', hashrateHs: 1n }), problem: 'invalidName' },
      { sample: report({ name: 's21\n', hashrateHs: 1n }), problem: 'invalidName' },
      { sample: report({ name: 'worker name', hashrateHs: 1n }), problem: 'invalidName' },
      {
        sample: report({ name: 's21', hashrateHs: 1n, userAgent: ['\0\n<script>'] }),
        problem: 'invalidUserAgent',
      },
      {
        sample: report({ name: 's21', hashrateHs: 1n, userAgent: ['<img>'] }),
        problem: 'invalidUserAgent',
      },
      {
        sample: report({ name: 's21', hashrateHs: 1n, sessionId: ['ab\n'] }),
        problem: 'invalidSession',
      },
    ];

    for (const { sample, problem } of cases) {
      const result = await actor().submitReports([sample]);
      expect(result).toEqual({
        err: { invalidReport: { index: 0n, problem: { [problem]: null } } },
      });
    }

    const ok = await actor().submitReports([
      report({
        name: 's21',
        hashrateHs: 8n,
        userAgent: ['cgminer/4.11.1 (Antminer S21)'],
        sessionId: ['sess-0001'],
      }),
    ]);
    expect(ok).toMatchObject({ ok: { accepted: 1n } });
    const miner = (await actor().getMiner(ADDRESS, 's21'))[0];
    expect(miner?.userAgent).toEqual(['cgminer/4.11.1 (Antminer S21)']);
    expect(miner?.sessionId).toEqual(['sess-0001']);
    expect(await actor().getMiners()).toHaveLength(1);
  });

  it('rejects a session time that is negative, before genesis, or far ahead', async () => {
    const negative = await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n, sessionStartedAt: [-1n] }),
    ]);
    expect(negative).toEqual({
      err: { invalidReport: { index: 0n, problem: { negativeSession: null } } },
    });

    const tooOld = await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n, sessionStartedAt: [GENESIS_NS - 1n] }),
    ]);
    expect(tooOld).toEqual({
      err: { invalidReport: { index: 0n, problem: { sessionTooOld: null } } },
    });

    const seeded = await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n, sessionStartedAt: [GENESIS_NS] }),
    ]);
    if (!('ok' in seeded)) throw new Error('genesis session was rejected');

    const far = await actor().submitReports([
      report({
        name: 's21',
        hashrateHs: 1n,
        sessionStartedAt: [seeded.ok.at + SESSION_SKEW_NS + SESSION_SKEW_NS],
      }),
    ]);
    expect(far).toEqual({
      err: { invalidReport: { index: 0n, problem: { sessionInFuture: null } } },
    });

    const atNow = await actor().submitReports([
      report({ name: 's21', hashrateHs: 2n, sessionStartedAt: [seeded.ok.at] }),
    ]);
    expect(atNow).toMatchObject({ ok: { accepted: 1n } });
    expect((await actor().getMiner(ADDRESS, 's21'))[0]?.sessionStartedAt).toEqual([
      seeded.ok.at,
    ]);
  });

  it('rejects a repeated address and name in one batch, including case folds', async () => {
    const same = await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n }),
      report({ name: 'bitaxe', hashrateHs: 2n }),
      report({ name: 's21', hashrateHs: 3n }),
    ]);
    expect(same).toEqual({
      err: { invalidReport: { index: 2n, problem: { duplicateMiner: null } } },
    });

    const folded = await actor().submitReports([
      report({ name: 's21', btcAddress: ADDRESS, hashrateHs: 1n }),
      report({ name: 's21', btcAddress: ADDRESS.toUpperCase(), hashrateHs: 9n }),
    ]);
    expect(folded).toEqual({
      err: { invalidReport: { index: 1n, problem: { duplicateMiner: null } } },
    });

    expect(await actor().getMiners()).toEqual([]);

    const distinct = await actor().submitReports([
      report({ name: 's21', hashrateHs: 1n }),
      report({ name: 's21', btcAddress: P2PKH_ADDRESS, hashrateHs: 2n }),
    ]);
    expect(distinct).toMatchObject({ ok: { accepted: 2n } });
    expect(await actor().getMiners()).toHaveLength(2);
  });
});
