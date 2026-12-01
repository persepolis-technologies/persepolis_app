# Persepolis

A canister for home Bitcoin miners. An Umbrel running [Public Pool](https://github.com/benjamin-wilson/public-pool) pushes its workers about once a minute. One call carries every miner, each with its own name and hashrate. The canister stamps the time and keeps the last 30 days.

Hashrate is hashes per second, the same unit as Public Pool's `workers[].hashRate`. One terahash is `1_000_000_000_000`.

## Endpoints

| Endpoint | Kind | What it does |
|---|---|---|
| `submitReports` | update | One push of up to 100 miners. Each report has its own name, Bitcoin address, and hashrate. Returns how many were accepted and the canister time. |
| `getMiners` | query | Every stored miner, ordered by address then name. Each entry includes the name, hashrate, and whether it was heard from in the last three minutes. |
| `getMiner` | query | One miner by Bitcoin address and name. Empty if that worker is unknown or older than 30 days. |
| `hashrateHistory` | query | That miner's chart. Pass `since` to start later than the 30-day window. |
| `poolStats` | query | Miner count, how many are live, address count, and the live hashrate total. |
| `addressStats` | query | The same totals for one Bitcoin address, plus the best difficulty seen there. |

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
};
```

`name` is the worker name from the pool, such as `bitaxe` or `nano3s`. Any name is accepted up to 64 characters. The name and the Bitcoin address together identify the miner. The caller principal owns that miner; a different caller cannot update it. An anonymous caller is rejected.

`bestDifficulty` is the worker's best share, floored. The canister keeps the highest value it has seen. `sessionStartedAt`, when sent, is the pool's session start in nanoseconds. `userAgent` and `sessionId` are optional.

```candid
type SubmitReceipt = record { accepted : nat; at : int };
type SubmitError = variant {
  anonymous;
  tooManyReports;
  invalidReport : record { index : nat; problem : ReportProblem };
  notOwner : record { index : nat };
};
```

A rejected push does not apply its reports. `invalidReport.index` and `notOwner.index` point at the report in the list that failed.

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
  firstSeen : int;
  lastSeen : int;
};
```

`active` is true when `lastSeen` is within the last three minutes. `firstSeen`, `lastSeen`, and chart times are canister time in nanoseconds.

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

`totalHashrateHs` sums miners heard from in the last three minutes. A quiet miner still counts in `minerCount` until it is older than 30 days. `addressStats` takes the Bitcoin address.

## Storage

- A push may contain up to 100 miners. Each keeps its own chart.
- Samples and miners older than 30 days are deleted. Queries hide them immediately; the next successful push removes them from the map.
- A hashrate above 10 EH/s (`10_000_000_000_000_000_000`) is rejected.
- Name: 64 characters. Bitcoin address: 128. User agent: 128. Session id: 32.

## Run it

[mops](https://cli.mops.one/) and the ICP CLI are required. Initialize the Motoko toolchain once with `mops toolchain init`.

```bash
icp network start -d
icp deploy
```

Push two miners in one call:

```bash
icp canister call persepolis_app submitReports '(vec {
  record {
    name = "bitaxe";
    btcAddress = "bc1qexampleaddress";
    hashrateHs = 1_000_000_000_000 : nat;
    bestDifficulty = 20_000 : nat;
    userAgent = opt "Bitaxe";
    sessionId = null;
    sessionStartedAt = null;
  };
  record {
    name = "nano3s";
    btcAddress = "bc1qexampleaddress";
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
icp canister call persepolis_app addressStats '("bc1qexampleaddress")' --query
icp canister call persepolis_app getMiner '("bc1qexampleaddress", "bitaxe")' --query
icp canister call persepolis_app hashrateHistory '("bc1qexampleaddress", "bitaxe", null)' --query
```

```bash
icp network stop
```

## Tests

Tests use Node.js 22.12 or newer. This repo pins that in `.nvmrc`.

```bash
nvm use
npm install
npx jest
```

`npx jest` rebuilds the canister and runs the suites against the fresh wasm. The suites cover report validation, pool queries, the 30-day window, and a push from 1,000 separate callers.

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
