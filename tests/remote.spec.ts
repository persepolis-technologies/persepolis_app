import { AnonymousIdentity } from '@icp-sdk/core/agent';
import { generateRandomIdentity } from '@dfinity/pic';
import { ADDRESS, report, useCanister } from './support';

const umbrel = generateRandomIdentity();
const otherUmbrel = generateRandomIdentity();
const alice = generateRandomIdentity();
const bob = generateRandomIdentity();
const { pic, actor } = useCanister();

async function seedMiner() {
  actor().setIdentity(umbrel);
  const submitted = await actor().submitReports([
    report({ name: 'bitaxe', hashrateHs: 1_000_000_000_000n }),
  ]);
  expect(submitted).toMatchObject({ ok: { accepted: 1n } });
}

describe('remote reboot', () => {
  it('lets an Umbrel set, replace, and clear its controllers', async () => {
    actor().setIdentity(umbrel);
    expect(await actor().getControllers()).toEqual([]);

    expect(await actor().setControllers([alice.getPrincipal(), bob.getPrincipal()])).toEqual({
      ok: null,
    });
    expect((await actor().getControllers()).map((principal) => principal.toText()).sort()).toEqual(
      [alice.getPrincipal().toText(), bob.getPrincipal().toText()].sort(),
    );

    expect(await actor().setControllers([alice.getPrincipal()])).toEqual({ ok: null });
    expect((await actor().getControllers()).map((principal) => principal.toText())).toEqual([
      alice.getPrincipal().toText(),
    ]);

    expect(await actor().setControllers([])).toEqual({ ok: null });
    expect(await actor().getControllers()).toEqual([]);
  });

  it('rejects anonymous, duplicate, and oversized controller lists', async () => {
    actor().setIdentity(new AnonymousIdentity());
    expect(await actor().setControllers([alice.getPrincipal()])).toEqual({
      err: { anonymous: null },
    });

    actor().setIdentity(umbrel);
    expect(await actor().setControllers([alice.getPrincipal(), alice.getPrincipal()])).toEqual({
      err: { duplicateController: null },
    });
    expect(await actor().setControllers([new AnonymousIdentity().getPrincipal()])).toEqual({
      err: { anonymousController: null },
    });

    const many = Array.from({ length: 9 }, () => generateRandomIdentity().getPrincipal());
    expect(await actor().setControllers(many)).toEqual({
      err: { tooManyControllers: null },
    });
    expect(await actor().getControllers()).toEqual([]);
  });

  it('lets a paired principal enqueue a reboot and blocks everyone else', async () => {
    await seedMiner();
    actor().setIdentity(umbrel);
    await actor().setControllers([alice.getPrincipal()]);

    actor().setIdentity(new AnonymousIdentity());
    expect(await actor().enqueueReboot(ADDRESS, 'bitaxe')).toEqual({
      err: { anonymous: null },
    });
    expect(await actor().canControl(ADDRESS, 'bitaxe')).toBe(false);

    actor().setIdentity(bob);
    expect(await actor().canControl(ADDRESS, 'bitaxe')).toBe(false);
    expect(await actor().enqueueReboot(ADDRESS, 'bitaxe')).toEqual({
      err: { notController: null },
    });

    actor().setIdentity(alice);
    expect(await actor().canControl(ADDRESS, 'bitaxe')).toBe(true);
    const queued = await actor().enqueueReboot(ADDRESS, 'bitaxe');
    expect(queued).toMatchObject({
      ok: {
        btcAddress: ADDRESS,
        name: 'bitaxe',
        status: { pending: null },
      },
    });
    expect(await actor().enqueueReboot(ADDRESS, 'bitaxe')).toEqual({
      err: { busy: null },
    });
    expect(await actor().enqueueReboot(ADDRESS, 'missing')).toEqual({
      err: { unknownMiner: null },
    });
  });

  it('lets only the owning Umbrel pull and ack, then reports the result', async () => {
    await seedMiner();
    actor().setIdentity(umbrel);
    await actor().setControllers([alice.getPrincipal()]);

    actor().setIdentity(alice);
    const queued = await actor().enqueueReboot(ADDRESS, 'bitaxe');
    if (!('ok' in queued)) throw new Error('expected queued reboot');
    const id = queued.ok.id;

    actor().setIdentity(bob);
    expect(await actor().pullIntents()).toEqual([]);
    expect(await actor().ackIntent(id, { ok: null })).toEqual({
      err: { notOwner: null },
    });

    actor().setIdentity(otherUmbrel);
    expect(await actor().pullIntents()).toEqual([]);

    actor().setIdentity(umbrel);
    const pulled = await actor().pullIntents();
    expect(pulled).toHaveLength(1);
    expect(pulled[0]?.id).toBe(id);

    expect(await actor().ackIntent(id, { failed: '' })).toEqual({
      err: { emptyReason: null },
    });
    const acked = await actor().ackIntent(id, { ok: null });
    expect(acked).toMatchObject({ ok: { id, status: { ok: null } } });
    expect(await actor().ackIntent(id, { ok: null })).toEqual({
      err: { notPending: null },
    });

    actor().setIdentity(alice);
    expect(await actor().getIntent(ADDRESS, 'bitaxe')).toEqual([
      expect.objectContaining({ id, status: { ok: null } }),
    ]);

    actor().setIdentity(bob);
    expect(await actor().getIntent(ADDRESS, 'bitaxe')).toEqual([]);
  });

  it('expires a pending reboot and drops delivery after unpairing', async () => {
    await seedMiner();
    actor().setIdentity(umbrel);
    await actor().setControllers([alice.getPrincipal()]);

    actor().setIdentity(alice);
    const queued = await actor().enqueueReboot(ADDRESS, 'bitaxe');
    if (!('ok' in queued)) throw new Error('expected queued reboot');

    await pic().advanceTime(15 * 60_000 + 1_000);
    await pic().tick();

    expect(await actor().getIntent(ADDRESS, 'bitaxe')).toEqual([
      expect.objectContaining({ status: { expired: null } }),
    ]);

    actor().setIdentity(umbrel);
    expect(await actor().pullIntents()).toEqual([]);

    actor().setIdentity(alice);
    const again = await actor().enqueueReboot(ADDRESS, 'bitaxe');
    expect(again).toMatchObject({ ok: { status: { pending: null } } });

    actor().setIdentity(umbrel);
    await actor().setControllers([]);
    expect(await actor().pullIntents()).toEqual([]);

    actor().setIdentity(alice);
    expect(await actor().enqueueReboot(ADDRESS, 'bitaxe')).toEqual({
      err: { notController: null },
    });
    expect(await actor().getIntent(ADDRESS, 'bitaxe')).toEqual([
      expect.objectContaining({ status: { failed: 'pairing removed' } }),
    ]);

    actor().setIdentity(umbrel);
    await actor().setControllers([alice.getPrincipal(), bob.getPrincipal()]);
    actor().setIdentity(alice);
    const queuedAgain = await actor().enqueueReboot(ADDRESS, 'bitaxe');
    expect(queuedAgain).toMatchObject({ ok: { status: { pending: null } } });

    actor().setIdentity(umbrel);
    await actor().setControllers([bob.getPrincipal()]);
    actor().setIdentity(umbrel);
    expect(await actor().pullIntents()).toEqual([]);
    actor().setIdentity(bob);
    expect(await actor().enqueueReboot(ADDRESS, 'bitaxe')).toMatchObject({
      ok: { status: { pending: null } },
    });
  });
});
