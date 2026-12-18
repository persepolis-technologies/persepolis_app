import type { Principal } from '@icp-sdk/core/principal';
import { PocketIc, type Actor } from '@dfinity/pic';
import { idlFactory, type _SERVICE, type BlockReport, type Report } from './declarations/persepolis_app.did';
import { latestCanisterWasm } from './latest-wasm';

/// BIP173 P2WSH. Sorts before `OTHER_ADDRESS`.
export const ADDRESS =
  'bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3';
/// BIP173 P2WPKH.
export const OTHER_ADDRESS = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';
/// BIP350 taproot.
export const TAPROOT_ADDRESS =
  'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0';
/// Genesis coinbase, mainnet P2PKH.
export const P2PKH_ADDRESS = '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa';
/// Version 0x05 and twenty 0x11 bytes. Mainnet P2SH.
export const P2SH_ADDRESS = '33FFrcn4Tv1qgGEuXPkkPdr44DuWp3RzPo';
/// Bitcoin genesis block, 2009-01-03T18:15:05Z, in nanoseconds.
export const GENESIS_NS = 1_231_006_505_000_000_000n;
/// Matches `maxSessionSkewNs` in src/limits.mo.
export const SESSION_SKEW_NS = 86_400_000_000_000n;
/// 2^128 - 1. Matches `maxBestDifficulty`.
export const MAX_DIFFICULTY = (1n << 128n) - 1n;

export const DAY_MS = 24 * 60 * 60 * 1000;
/// Matches `retentionNs` in src/limits.mo: 30 days.
export const RETENTION_NS = 2_592_000_000_000_000n;

export function foundBlock(
  fields: Partial<BlockReport> & Pick<BlockReport, 'name' | 'height'>,
): BlockReport {
  return {
    btcAddress: ADDRESS,
    sessionId: ['abcd1234'],
    ...fields,
  };
}

export function report(fields: Partial<Report> & Pick<Report, 'name' | 'hashrateHs'>): Report {
  return {
    btcAddress: ADDRESS,
    bestDifficulty: 1_000_000n,
    userAgent: ['Antminer S21'],
    sessionId: ['sess0001'],
    sessionStartedAt: [],
    deviceCount: [],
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
