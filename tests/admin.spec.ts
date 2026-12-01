import { AnonymousIdentity } from '@icp-sdk/core/agent';
import { Principal } from '@icp-sdk/core/principal';
import { PocketIc, generateRandomIdentity, type Actor } from '@dfinity/pic';
import type { _SERVICE } from './declarations/persepolis_app.did';
import { ADDRESS, report, setupCanister } from './support';

const BUILT_IN_ADMIN = '24guz-rclqe-youvp-gae6e-m2xny-cxcbs-lo3ql-chxxz-g3yjo-par6n-vae';
const REASON = 'hashrate spike';

const owner = generateRandomIdentity();
const alice = generateRandomIdentity();
const bob = generateRandomIdentity();

describe('admins', () => {
  let pic: PocketIc;
  let actor: Actor<_SERVICE>;

  beforeEach(async () => {
    const setup = await setupCanister(owner.getPrincipal());
    pic = setup.pic;
    actor = setup.actor;
    actor.setIdentity(owner);
  });

  afterEach(async () => {
    await pic.tearDown();
  });

  it('records the installing principal and the built-in principal as admins', async () => {
    const listed = await actor.getAdmins();
    expect('ok' in listed).toBe(true);
    if (!('ok' in listed)) return;

    expect(listed.ok.map((principal) => principal.toText()).sort()).toEqual(
      [owner.getPrincipal().toText(), BUILT_IN_ADMIN].sort(),
    );
    expect(Principal.fromText(BUILT_IN_ADMIN).isAnonymous()).toBe(false);
  });

  it('rejects a caller who is not an admin and leaves the miner in place', async () => {
    actor.setIdentity(alice);
    await actor.submitReports([report({ name: 's21', hashrateHs: 10n })]);

    actor.setIdentity(bob);
    const notAdmin = { err: { notAdmin: null } };
    expect(await actor.removeMiner(ADDRESS, 's21', REASON)).toEqual({
      err: { notOwner: null },
    });
    expect(await actor.pauseMiner(ADDRESS, 's21', { pause: null }, REASON)).toEqual(notAdmin);
    expect(await actor.pauseMiner(ADDRESS, 's21', { resume: null }, REASON)).toEqual(notAdmin);
    expect(await actor.pauseCanister({ pause: null }, REASON)).toEqual(notAdmin);
    expect(await actor.pauseCanister({ resume: null }, REASON)).toEqual(notAdmin);
    expect(await actor.getAdmins()).toEqual(notAdmin);
    expect(await actor.getAuditLog()).toEqual(notAdmin);

    actor.setIdentity(new AnonymousIdentity());
    expect(await actor.removeMiner(ADDRESS, 's21', REASON)).toEqual({
      err: { notOwner: null },
    });
    expect(await actor.getAdmins()).toEqual(notAdmin);

    expect((await actor.poolStats()).paused).toBe(false);
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(10n);
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.paused).toBe(false);
  });

  it('pauses one miner so that worker cannot push', async () => {
    actor.setIdentity(alice);
    await actor.submitReports([
      report({ name: 's21', hashrateHs: 10n }),
      report({ name: 'bitaxe', hashrateHs: 3n }),
    ]);

    actor.setIdentity(owner);
    expect(await actor.pauseMiner(ADDRESS, 's21', { pause: null }, REASON)).toEqual({ ok: null });
    expect(await actor.pauseMiner(ADDRESS, 'missing', { pause: null }, REASON)).toEqual({
      err: { unknownMiner: null },
    });
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.paused).toBe(true);

    actor.setIdentity(alice);
    const blocked = await actor.submitReports([
      report({ name: 'bitaxe', hashrateHs: 9n }),
      report({ name: 's21', hashrateHs: 99n }),
    ]);
    expect(blocked).toEqual({ err: { minerPaused: { index: 1n } } });
    expect((await actor.getMiner(ADDRESS, 'bitaxe'))[0]?.hashrateHs).toBe(3n);
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(10n);

    const onlyPaused = await actor.submitReports([
      report({ name: 's21', hashrateHs: 99n }),
    ]);
    expect(onlyPaused).toEqual({ err: { minerPaused: { index: 0n } } });

    const other = await actor.submitReports([
      report({ name: 'bitaxe', hashrateHs: 4n }),
    ]);
    expect(other).toMatchObject({ ok: { accepted: 1n } });
    expect((await actor.getMiner(ADDRESS, 'bitaxe'))[0]?.hashrateHs).toBe(4n);

    actor.setIdentity(owner);
    expect(await actor.pauseMiner(ADDRESS, 's21', { resume: null }, REASON)).toEqual({ ok: null });
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.paused).toBe(false);

    actor.setIdentity(alice);
    const resumed = await actor.submitReports([
      report({ name: 's21', hashrateHs: 11n }),
    ]);
    expect(resumed).toMatchObject({ ok: { accepted: 1n } });
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(11n);
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.paused).toBe(false);
  });

  it('removes a miner, and a pause keeps blocking that worker after removal', async () => {
    actor.setIdentity(alice);
    await actor.submitReports([
      report({ name: 's21', hashrateHs: 10n }),
      report({ name: 'bitaxe', hashrateHs: 3n }),
    ]);

    actor.setIdentity(owner);
    expect(await actor.removeMiner(ADDRESS, 'missing', REASON)).toEqual({
      err: { unknownMiner: null },
    });
    expect(await actor.removeMiner(ADDRESS, 'bitaxe', REASON)).toEqual({ ok: null });
    expect(await actor.getMiner(ADDRESS, 'bitaxe')).toEqual([]);

    actor.setIdentity(alice);
    const recreated = await actor.submitReports([
      report({ name: 'bitaxe', hashrateHs: 5n }),
    ]);
    expect(recreated).toMatchObject({ ok: { accepted: 1n } });

    actor.setIdentity(owner);
    expect(await actor.pauseMiner(ADDRESS, 's21', { pause: null }, REASON)).toEqual({ ok: null });
    expect(await actor.removeMiner(ADDRESS, 's21', REASON)).toEqual({ ok: null });
    expect(await actor.getMiner(ADDRESS, 's21')).toEqual([]);

    actor.setIdentity(alice);
    const stillPaused = await actor.submitReports([
      report({ name: 's21', hashrateHs: 1n }),
    ]);
    expect(stillPaused).toEqual({ err: { minerPaused: { index: 0n } } });
    expect(await actor.getMiner(ADDRESS, 's21')).toEqual([]);

    actor.setIdentity(owner);
    expect(await actor.pauseMiner(ADDRESS, 's21', { resume: null }, REASON)).toEqual({ ok: null });
    actor.setIdentity(alice);
    const allowed = await actor.submitReports([
      report({ name: 's21', hashrateHs: 8n }),
    ]);
    expect(allowed).toMatchObject({ ok: { accepted: 1n } });
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.owner.toText()).toBe(
      alice.getPrincipal().toText(),
    );
  });

  it('pauses the canister so nobody can push, while queries still answer', async () => {
    actor.setIdentity(alice);
    await actor.submitReports([report({ name: 's21', hashrateHs: 10n })]);

    actor.setIdentity(owner);
    expect((await actor.poolStats()).paused).toBe(false);
    expect(await actor.pauseCanister({ pause: null }, REASON)).toEqual({ ok: null });
    expect((await actor.poolStats()).paused).toBe(true);

    actor.setIdentity(alice);
    const blocked = await actor.submitReports([
      report({ name: 's21', hashrateHs: 99n }),
    ]);
    expect(blocked).toEqual({ err: { canisterPaused: null } });
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(10n);
    expect((await actor.poolStats()).minerCount).toBe(1n);

    actor.setIdentity(owner);
    expect(await actor.pauseCanister({ resume: null }, REASON)).toEqual({ ok: null });
    expect((await actor.poolStats()).paused).toBe(false);

    actor.setIdentity(alice);
    const resumed = await actor.submitReports([
      report({ name: 's21', hashrateHs: 12n }),
    ]);
    expect(resumed).toMatchObject({ ok: { accepted: 1n } });
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.hashrateHs).toBe(12n);
  });

  it('requires a reason and records the action', async () => {
    actor.setIdentity(alice);
    await actor.submitReports([report({ name: 's21', hashrateHs: 10n })]);

    actor.setIdentity(owner);
    expect(await actor.pauseMiner(ADDRESS, 's21', { pause: null }, '')).toEqual({
      err: { emptyReason: null },
    });
    expect(await actor.pauseCanister({ pause: null }, 'x'.repeat(257))).toEqual({
      err: { reasonTooLong: null },
    });
    expect((await actor.getMiner(ADDRESS, 's21'))[0]?.paused).toBe(false);
    expect((await actor.poolStats()).paused).toBe(false);

    expect(
      await actor.pauseMiner(ADDRESS, 's21', { pause: null }, 'hashrate spike'),
    ).toEqual({ ok: null });
    expect(await actor.pauseCanister({ pause: null }, 'pool wide abuse')).toEqual({
      ok: null,
    });
    expect(await actor.removeMiner(ADDRESS, 's21', 'left the pool')).toEqual({
      ok: null,
    });

    const log = await actor.getAuditLog();
    expect('ok' in log).toBe(true);
    if (!('ok' in log)) return;

    expect(log.ok.map((entry) => entry.reason)).toEqual([
      'hashrate spike',
      'pool wide abuse',
      'left the pool',
    ]);
    expect(log.ok.every((entry) => entry.by.toText() === owner.getPrincipal().toText())).toBe(
      true,
    );
    expect(log.ok[0]?.action).toEqual({ pause: null });
    expect(log.ok[0]?.target).toEqual({ miner: { btcAddress: ADDRESS, name: 's21' } });
    expect(log.ok[1]?.action).toEqual({ pause: null });
    expect(log.ok[1]?.target).toEqual({ canister: null });
    expect(log.ok[2]?.action).toEqual({ remove: null });
    expect(log.ok[0]?.at).toBeGreaterThan(0n);

    actor.setIdentity(bob);
    expect(await actor.getAuditLog()).toEqual({ err: { notAdmin: null } });
  });

  it('keeps the latest hundred audit entries', async () => {
    for (let index = 0; index < 101; index += 1) {
      expect(await actor.pauseCanister({ pause: null }, `n${index}`)).toEqual({
        ok: null,
      });
    }

    const log = await actor.getAuditLog();
    expect('ok' in log).toBe(true);
    if (!('ok' in log)) return;
    expect(log.ok).toHaveLength(100);
    expect(log.ok[0]?.reason).toBe('n1');
    expect(log.ok[99]?.reason).toBe('n100');
  });
});
