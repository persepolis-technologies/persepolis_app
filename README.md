# Persepolis

A canister for home Bitcoin miners. An Umbrel running [Public Pool](https://github.com/benjamin-wilson/public-pool) pushes its workers about once a minute. One call carries every miner, each with its own name and hashrate. The canister stamps the time and keeps the last 30 days.

Hashrate is hashes per second, the same unit as Public Pool's `workers[].hashRate`. One terahash is `1_000_000_000_000`.

## Endpoints

| Endpoint | Kind | What it does |
|---|---|---|
| `submitReports` | update | One push of up to 100 miners. Each report has its own name, Bitcoin address, and hashrate. Returns how many were accepted and the canister time. Refused while the canister or that miner is paused. |
| `submitBlocks` | update | One push of up to 100 Bitcoin blocks found on the caller's Public Pool. A block is stored only when that caller already has a miner at the address. The same block can be pushed again, and a new name for that address replaces the stored name. A different address at the same height is rejected. |
| `getMiners` | query | Every stored miner, ordered by address then name. Each entry includes the name, hashrate, whether it was heard from in the last three minutes, and whether an admin has paused it. |
| `getMiner` | query | One miner by Bitcoin address and name, including whether it is paused. Empty if that worker is unknown or older than 30 days. |
| `hashrateHistory` | query | That miner's chart. Pass `since` to start later than the 30-day window. |
| `poolStats` | query | Miner count, how many are live, address count, the live hashrate total, and whether the canister is paused. The miner counts add up the sessions behind each name. |
| `getBlocks` | query | Every stored Bitcoin block, newest height first. |
| `getBlocksByAddress` | query | The blocks found by one Bitcoin address, newest height first. |
| `addressStats` | query | The same totals for one Bitcoin address, plus the best difficulty seen there. |
| `removeMiner` | update | Installing principal only. Delete one miner by Bitcoin address and name. Requires a reason. |
| `pauseMiner` | update | Admin. Pause or resume one miner. Requires a reason. A paused miner cannot push. Its chart stays. |
| `pauseCanister` | update | Admin. Pause or resume every push. Requires a reason. Queries still answer. |
| `getAdmins` | query | Admin. The admin principals. Anyone else gets `notAdmin`. |
| `getAuditLog` | query | Admin. Who paused, resumed, or removed, when, and why. |
| `setControllers` | update | Umbrel. Replace the id.ai principals that may reboot miners this caller owns. At most 8. An empty list clears pairing. A pending reboot from a User ID that is no longer paired is marked failed. |
| `getControllers` | query | The caller's paired principals. |
| `canControl` | query | True when the caller is paired for that miner. |
| `enqueueReboot` | update | Paired principal. Queue one reboot for a miner. |
| `pullIntents` | query | Owning Umbrel. Pending reboots for miners this caller owns. Expired requests and requests from a User ID that is no longer paired are left out. This read does not change stored state. |
| `ackIntent` | update | Owning Umbrel. Record whether the reboot succeeded. |
| `getIntent` | query | Latest reboot for that miner, visible to the owner, the requester, or a paired principal. |

The interface is [`persepolis_app.did`](./persepolis_app.did).

### `submitReports`

```candid
submitReports : (vec Report) -> (variant { ok : SubmitReceipt; err : SubmitError })
```

```candid
type Report = record {
  btcAddress : text;
  name : text;
  hashrateHs : nat;
  bestDifficulty : nat;
  userAgent : opt text;
  sessionId : opt text;
  sessionStartedAt : opt int;
  deviceCount : opt nat;
};
```

`name` is the worker name from the pool, such as `bitaxe` or `nano3s`. Public Pool stores `worker` when the miner did not set one, and shows the device name on its own page. The Umbrel sends that device name in that case, such as `cgminer`. It is 1 to 64 characters from `A-Z`, `a-z`, `0-9`, and `._:-`. The name and the Bitcoin address together identify the miner. The caller principal owns that miner; a different caller cannot update it. An anonymous caller is rejected.

`btcAddress` is a mainnet address: bech32 (`bc1q`), bech32m (`bc1p`), or base58 (`1` or `3`). Bech32 is stored in lowercase, so `BC1Q...` and `bc1q...` are the same miner. Base58 keeps its original case. A batch that repeats an address and name is rejected, and so is an empty batch.

`deviceCount` is how many pool sessions share this address and name. Several miners that kept the default worker name are one row, and this count is how many of them are hashing. Null or zero, from an older Umbrel, means one. A count above 100 is stored as 100.

`bestDifficulty` is the worker's best share, floored. The canister keeps the highest value it has seen, up to `2^128 - 1`. The field stays `nat`. `sessionStartedAt`, when sent, is the pool's session start in nanoseconds, from the Bitcoin genesis block through one day after canister time. `userAgent` and `sessionId` are optional. A user agent may also contain space, `/`, `+`, and parentheses. A session id uses the same characters as a name. Control characters and HTML are rejected.

```candid
type SubmitReceipt = record { accepted : nat; at : int };
type SubmitError = variant {
  anonymous;
  tooManyReports;
  emptyBatch;
  invalidReport : record { index : nat; problem : ReportProblem };
  notOwner : record { index : nat };
  canisterPaused;
  minerPaused : record { index : nat };
};
```

A rejected push does not apply its reports. `invalidReport.index`, `notOwner.index`, and `minerPaused.index` point at the report in the list that failed.

`canisterPaused` means an admin has paused the whole canister, so no push is accepted. An anonymous caller still gets `anonymous`. `minerPaused` means that worker is paused. The rest of the batch is not written.

### `submitBlocks`

```candid
submitBlocks : (vec BlockReport) -> (variant { ok : SubmitReceipt; err : SubmitBlocksError })

type BlockReport = record {
  btcAddress : text;
  name : text;
  height : nat;
  sessionId : opt text;
};
```

`name` is the worker that found the block, `worker` on Public Pool's `blocksFound`. When that name is the default `worker`, the Umbrel sends the device name instead, such as `cgminer`. `btcAddress` is `minerAddress`. `height` is the block height, from 1 through 10,000,000. `sessionId` is optional and uses the same rules as a miner session.

The caller has to already own a miner at that address. An address with no stored miner is `unknownAddress`. A miner owned by someone else is `notOwner`. Pushing the same height and address again is accepted. The same worker name leaves the stored time and session as they were. A new worker name on that address replaces the stored name and keeps the original time. Pushing that height for a different address is `blockConflict`. A rejected batch writes nothing.

`foundAt` is the canister time of the first accepted push. Public Pool's block list does not include a timestamp. The block stays stored after the miner is removed or ages out of the 30-day window.

```candid
type BlockView = record {
  btcAddress : text;
  name : text;
  height : nat;
  sessionId : opt text;
  foundAt : int;
};

getBlocks : () -> (vec BlockView) query;
getBlocksByAddress : (text) -> (vec BlockView) query;
```

A paused canister refuses block pushes too. `getBlocks` and `getBlocksByAddress` still answer.

### `getMiners` and `getMiner`

```candid
getMiners : () -> (vec MinerView) query;
getMiner : (text, text) -> (opt MinerView) query;
```

`getMiner` takes the Bitcoin address, then the worker name.

```candid
type MinerView = record {
  btcAddress : text;
  name : text;
  owner : principal;
  userAgent : opt text;
  sessionId : opt text;
  sessionStartedAt : opt int;
  bestDifficulty : nat;
  hashrateHs : nat;
  active : bool;
  paused : bool;
  firstSeen : int;
  lastSeen : int;
};
```

`active` is true when `lastSeen` is within the last three minutes. `paused` is true when an admin has paused that worker. `firstSeen`, `lastSeen`, and chart times are canister time in nanoseconds.

### `hashrateHistory`

```candid
hashrateHistory : (text, text, opt int) -> (opt vec HashratePoint) query;

type HashratePoint = record { at : int; hashrateHs : nat };
```

Arguments are the Bitcoin address, the worker name, and an optional `since` timestamp. The result is empty when that miner is unknown or older than 30 days. One point is kept per minute; a second push in the same minute replaces the previous point.

### `poolStats` and `addressStats`

```candid
poolStats : () -> (PoolStats) query;
addressStats : (text) -> (AddressStats) query;

type PoolStats = record {
  minerCount : nat;
  activeMinerCount : nat;
  addressCount : nat;
  totalHashrateHs : nat;
  paused : bool;
  asOf : int;
};

type AddressStats = record {
  btcAddress : text;
  minerCount : nat;
  activeMinerCount : nat;
  totalHashrateHs : nat;
  bestDifficulty : nat;
  asOf : int;
};
```

`totalHashrateHs` sums miners heard from in the last three minutes. A quiet miner still counts in `minerCount` until it is older than 30 days. `paused` is true while the canister is refusing pushes. `addressStats` takes the Bitcoin address.

### Admins

The principal that installs the canister is the owner and an admin. An anonymous installer is not. Only the owner can delete a miner. Anyone else who calls `removeMiner` gets `notOwner`. This principal is also an admin, and can pause or resume, but cannot delete:

`24guz-rclqe-youvp-gae6e-m2xny-cxcbs-lo3ql-chxxz-g3yjo-par6n-vae`

Every other admin call checks the caller. Anyone else gets `notAdmin`, which means the caller is not an admin. The call changes nothing.

```candid
type AdminError = variant {
  notAdmin;
  notOwner;
  unknownMiner;
  emptyReason;
  reasonTooLong;
};
type Pause = variant { pause; resume };
type AuditEntry = record {
  at : int;
  by : principal;
  action : variant { pause; resume; remove };
  target : variant {
    canister;
    miner : record { btcAddress : text; name : text };
  };
  reason : text;
};

removeMiner : (text, text, text) -> (variant { ok; err : AdminError });
pauseMiner : (text, text, Pause, text) -> (variant { ok; err : AdminError });
pauseCanister : (Pause, text) -> (variant { ok; err : AdminError });
getAdmins : () -> (variant { ok : vec principal; err : AdminError }) query;
getAuditLog : () -> (variant { ok : vec AuditEntry; err : AdminError }) query;
```

`removeMiner` and `pauseMiner` take the Bitcoin address, then the worker name. `pauseMiner` and `pauseCanister` also take `pause` or `resume`. The last argument on each call is the reason. An empty reason is `emptyReason`. A reason longer than 256 characters is `reasonTooLong`. `unknownMiner` means no stored miner has that pair. `removeMiner` deletes the chart. `pause` leaves the chart and refuses later pushes for that worker. `getMiner` shows that on `paused`. The pause stays after a removal, so the same worker cannot register again until `resume`. `resume` clears a pause even when the miner record is already gone.

`poolStats.paused` reports whether the canister is refusing pushes. Queries keep working, and a paused miner's last sample stays in the pool totals until it ages out of the three-minute window.

`getAuditLog` is oldest first. Each entry has the caller, the canister time, the action, the miner or the whole canister, and the reason. The canister keeps the latest 100 entries.

## Storage

- A push may contain up to 100 miners. Each keeps its own chart.
- Samples and miners older than 30 days are deleted. Queries hide them immediately; the next successful push removes them from the map.
- A hashrate above 10 EH/s (`10_000_000_000_000_000_000`) is rejected.
- A best difficulty above `2^128 - 1` is rejected. The stored field stays `nat`, so an upgrade does not rewrite miner records.
- Name: 64 characters from `A-Z a-z 0-9 . _ : -`. Bitcoin address: a mainnet bech32, bech32m, or base58 address, at most 128 characters before that check. User agent: 128 characters, the name set plus space `/ + ( )`. Session id: 32 characters from the name set. Pause reason: 256.
- `sessionStartedAt` is not negative, not before the Bitcoin genesis block, and not more than one day ahead of canister time.
- An empty push is rejected and does not prune. Two reports in one push cannot share an address and name.
- A found block is kept on its own. Deleting a miner, or letting it age out, does not delete the block. The same height cannot be stored twice.

## Setup

Node.js 22.12 or newer. `.nvmrc` is `22`, so `nvm use` selects a current Node 22. `node -v` should print 22.12 or higher before installing.

On Linux the `icp` binary needs `libdbus`, OpenSSL 3, and CA certificates. Ubuntu and Debian:

```bash
sudo apt-get install -y libdbus-1-3 libssl3 ca-certificates
```

`npm ci` installs the pinned toolchain into `node_modules/.bin`. Nothing else has to be installed globally. `icp build` runs the `@dfinity/motoko@v5.1.0` recipe, which calls `mops` and `ic-wasm`. `ic-wasm` has to be on `PATH`; the export below puts the pinned binaries there.

| Tool | Version | Pin |
|---|---|---|
| icp-cli | 1.9.0 | `package.json` `@icp-sdk/icp-cli` |
| ic-wasm | 1.0.0 | `package.json` `@icp-sdk/ic-wasm` |
| mops | 3.8.0 | `package.json` `ic-mops` |
| moc | 1.14.0 | `mops.toml` `[toolchain]` |
| mo:core | 2.7.1 | `mops.toml` `[dependencies]`, locked in `mops.lock` |

`icp.yaml` points the editor schema at icp-cli 1.9.0, the same release `package.json` installs.

```bash
nvm use
npm ci
export PATH="$PWD/node_modules/.bin:$PATH"
npm run check
npm run build
npm run check-stable
npm test
```

`npm run check` is `mops check --locked`. That typechecks, then runs the stable-compatibility check. `npm run check-stable` is that check on its own. `npm run build` is `mops build --locked`. The first Motoko command downloads moc 1.14.0 into `~/.cache/mops`. `--locked` refuses to continue when `mops.lock` is missing or stale.

`icp build` (what `npm test` runs before Jest) writes the wasm to `.icp/cache/artifacts/.modules/<sha256>.wasm`. `.icp/cache/artifacts/.refs/persepolis_app` is the 64-character hash of that file. Tests follow the ref. A module left at `.icp/cache/artifacts/persepolis_app` by an older icp-cli still works.

`deployed/persepolis_app.most` is the stable signature `mops build` emits for the source on main. It is the baseline `mops check-stable` compares against. It was not read from the mainnet canister: `motoko:stable-types` on `ruzk3-viaaa-aaaae-qku6a-cai` is private, and rebuilding this repo does not reproduce that canister's module hash. The public `candid:service` section does match [`persepolis_app.did`](./persepolis_app.did). After a deploy you mean this file to describe, run `mops deployed` and commit the updated `.most`.

## Run it

With `node_modules/.bin` on `PATH` from the setup above:

```bash
icp network start -d
icp deploy
```

`icp deploy` upgrades a canister that is already installed. The upgrade keeps miners, found blocks, admins, pause flags, the owner, the audit log, paired controllers, and reboot intents. After it finishes, read `poolStats` and `getMiners` and confirm the counts you expect are still there. The same command with `-e ic` upgrades the live canister.

`--mode reinstall` wipes that state and installs from empty. Use it on a local canister while there is nothing to keep, or in the rare case where you mean to throw the pool away. Leave it alone once real miners are reporting.

```bash
icp deploy --mode reinstall
```

Push two miners in one call:

```bash
icp canister call persepolis_app submitReports '(vec {
  record {
    name = "bitaxe";
    btcAddress = "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4";
    hashrateHs = 1_000_000_000_000 : nat;
    bestDifficulty = 20_000 : nat;
    userAgent = opt "Bitaxe";
    sessionId = null;
    sessionStartedAt = null;
  };
  record {
    name = "nano3s";
    btcAddress = "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4";
    hashrateHs = 120_000_000_000_000 : nat;
    bestDifficulty = 5_000_000 : nat;
    userAgent = opt "Antminer Nano 3S";
    sessionId = null;
    sessionStartedAt = null;
  };
})'
```

Read them back:

```bash
icp canister call persepolis_app getMiners --query '()'
icp canister call persepolis_app poolStats --query '()'
icp canister call persepolis_app addressStats '("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4")' --query
icp canister call persepolis_app getMiner '("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4", "bitaxe")' --query
icp canister call persepolis_app hashrateHistory '("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4", "bitaxe", null)' --query
```

Pause a worker, or the whole canister, then resume. These calls have to come from an admin, and each one needs a reason. `removeMiner` has to come from the installing principal. `getAuditLog` shows what was recorded:

```bash
icp canister call persepolis_app pauseMiner '("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4", "bitaxe", variant { pause }, "hashrate spike")'
icp canister call persepolis_app pauseCanister '(variant { pause }, "pool wide abuse")'
icp canister call persepolis_app poolStats --query '()'
icp canister call persepolis_app getMiner '("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4", "bitaxe")' --query
icp canister call persepolis_app getAuditLog --query '()'
icp canister call persepolis_app pauseCanister '(variant { resume }, "abuse stopped")'
icp canister call persepolis_app pauseMiner '("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4", "bitaxe", variant { resume }, "worker cleared")'
icp canister call persepolis_app removeMiner '("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4", "bitaxe", "left the pool")'
```

```bash
icp network stop
```

## Tests

`npm test` runs Jest. Global setup runs `icp build`, then the suites install that wasm in PocketIC. PocketIC comes from the `@dfinity/pic` install. The suites cover report validation, found blocks, pool queries, the 30-day window, a push from 1,000 separate callers, the admin pause, remove, and audit log, and paired reboot intents.

## Editor

The Motoko language server only picks up the migration directory from `.vscode/settings.json`, and that path has to be absolute. Keep the file local:

```json
{
  "motoko.extraFlags": [
    "--enhanced-migration=/absolute/path/to/persepolis_app/src/migrations"
  ]
}
```

## License

MIT. See [LICENSE](./LICENSE).
