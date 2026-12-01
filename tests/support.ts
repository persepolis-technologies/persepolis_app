import type { Principal } from '@icp-sdk/core/principal';
import { PocketIc, type Actor } from '@dfinity/pic';
import { idlFactory, type _SERVICE, type Report } from './declarations/persepolis_app.did';
import { latestCanisterWasm } from './latest-wasm';

export const ADDRESS = 'bc1qexampleaddress';
export const OTHER_ADDRESS = 'bc1qsecondaddress';

export const DAY_MS = 24 * 60 * 60 * 1000;
/// Matches `retentionNs` in src/limits.mo: 30 days.
export const RETENTION_NS = 2_592_000_000_000_000n;

export function report(fields: Partial<Report> & Pick<Report, 'name' | 'hashrateHs'>): Report {
  return {
    btcAddress: ADDRESS,
    bestDifficulty: 1_000_000n,
    userAgent: ['Antminer S21'],
    sessionId: ['sess0001'],
    sessionStartedAt: [],
    ...fields,
  };
}

export async function setupCanister(sender?: Principal): Promise<{
  pic: PocketIc;
  actor: Actor<_SERVICE>;
}> {
  const pic = await PocketIc.create(process.env.PIC_URL);
  const fixture = await pic.setupCanister<_SERVICE>({
    idlFactory,
    wasm: latestCanisterWasm(),
    sender,
  });
  return { pic, actor: fixture.actor };
}

export function useCanister(): {
  pic: () => PocketIc;
  actor: () => Actor<_SERVICE>;
} {
  let pic: PocketIc | undefined;
  let actor: Actor<_SERVICE> | undefined;

  beforeEach(async () => {
    const setup = await setupCanister();
    pic = setup.pic;
    actor = setup.actor;
  });

  afterEach(async () => {
    await pic?.tearDown();
  });

  return {
    pic: () => {
      if (!pic) throw new Error('Canister is not set up');
      return pic;
    },
    actor: () => {
      if (!actor) throw new Error('Canister is not set up');
      return actor;
    },
  };
}
