import Principal "mo:core/Principal";
import Queue "mo:core/Queue";

module {
  /// One chart point. `at` is canister time in nanoseconds. `hashrateHs` is hashes per second.
  public type HashratePoint = {
    at : Int;
    hashrateHs : Nat;
  };

  public type Miner = {
    btcAddress : Text;
    name : Text;
    owner : Principal;
    var userAgent : ?Text;
    var sessionId : ?Text;
    var sessionStartedAt : ?Int;
    var bestDifficulty : Nat;
    firstSeen : Int;
    var lastSeen : Int;
    var hashrateHs : Nat;
    /// How many pool sessions share this address and name. One when the push omitted the count.
    var deviceCount : Nat;
    samples : Queue.Queue<HashratePoint>;
  };

  /// What an Umbrel sends for one Public Pool worker.
  /// `name` is the stratum worker name. Public Pool stores `worker` when the
  /// miner did not set one, and shows the device (its user agent) on the pool
  /// page. The Umbrel sends that device name in that case, such as `cgminer`.
  /// `hashrateHs` is `workers[].hashRate` from `GET /api/client/:address`, in hashes per second.
  /// `bestDifficulty` is that worker's best share, floored. Values above 2^128 - 1 are rejected.
  /// `sessionStartedAt`, when sent, is the pool session start in nanoseconds.
  /// It has to fall between the Bitcoin genesis block and one day after canister time.
  /// `btcAddress` is a mainnet bech32, bech32m, or base58 address. Bech32 is stored lowercase.
  public type Report = {
    btcAddress : Text;
    name : Text;
    hashrateHs : Nat;
    bestDifficulty : Nat;
    userAgent : ?Text;
    sessionId : ?Text;
    sessionStartedAt : ?Int;
    /// Sessions behind this name. Null from an older Umbrel means one.
    deviceCount : ?Nat;
  };

  /// One Bitcoin block a Public Pool worker found.
  /// `height` and `btcAddress` come from `blocksFound` on `GET /api/pool`.
  /// `name` is that record's `worker`. When the pool stored the default name
  /// `worker`, the Umbrel sends the device name instead, such as `cgminer`.
  /// `sessionId` is that same record.
  /// The pool does not send the time, so `foundAt` is the canister time of the first push.
  /// A block stays after the worker ages out of the 30-day miner window.
  public type FoundBlock = {
    height : Nat;
    btcAddress : Text;
    name : Text;
    sessionId : ?Text;
    foundAt : Int;
  };

  public type BlockReport = {
    btcAddress : Text;
    name : Text;
    height : Nat;
    sessionId : ?Text;
  };

  public type BlockView = {
    height : Nat;
    btcAddress : Text;
    name : Text;
    sessionId : ?Text;
    foundAt : Int;
  };

  public type ReportProblem = {
    #emptyName;
    #emptyAddress;
    #nameTooLong;
    #addressTooLong;
    #userAgentTooLong;
    #sessionTooLong;
    #hashrateTooHigh;
    #difficultyTooHigh;
    #invalidName;
    #invalidAddress;
    #invalidUserAgent;
    #invalidSession;
    #negativeSession;
    #sessionTooOld;
    #sessionInFuture;
    /// This address and name already appeared earlier in the same batch.
    #duplicateMiner;
  };

  public type BlockProblem = {
    #emptyName;
    #emptyAddress;
    #nameTooLong;
    #addressTooLong;
    #sessionTooLong;
    #invalidName;
    #invalidAddress;
    #invalidSession;
    #heightTooLow;
    #heightTooHigh;
    /// This height already appeared earlier in the same batch.
    #duplicateBlock;
  };

  public type SubmitBlocksError = {
    #anonymous;
    #tooManyBlocks;
    /// No blocks. Nothing is read or written.
    #emptyBatch;
    #invalidBlock : { index : Nat; problem : BlockProblem };
    /// A miner for this address is stored, and this caller does not own it.
    #notOwner : { index : Nat };
    /// No stored miner for this address, so the block cannot be attributed.
    #unknownAddress : { index : Nat };
    /// This height is already stored for a different address.
    #blockConflict : { index : Nat };
    #canisterPaused;
  };

  public type SubmitError = {
    #anonymous;
    #tooManyReports;
    /// No reports. Nothing is read or written.
    #emptyBatch;
    #invalidReport : { index : Nat; problem : ReportProblem };
    #notOwner : { index : Nat };
    /// Pushes are refused while the canister is paused.
    #canisterPaused;
    /// This report's worker is paused. `index` points at that report. The rest of the batch is not applied.
    #minerPaused : { index : Nat };
  };

  /// Admin calls return `notAdmin` when the caller is not an admin.
  /// `notOwner` means the caller is not the installing principal.
  public type AdminError = {
    #notAdmin;
    #notOwner;
    #unknownMiner;
    #emptyReason;
    #reasonTooLong;
  };

  public type Pause = {
    #pause;
    #resume;
  };

  /// `ownerRecorded` is set once, when the installing principal is stored.
  /// `owner` is that principal. Only they can remove a miner.
  public type Control = {
    var ownerRecorded : Bool;
    var owner : ?Principal;
    var canisterPaused : Bool;
  };

  public type AuditAction = {
    #pause;
    #resume;
    #remove;
  };

  public type AuditTarget = {
    #canister;
    #miner : { btcAddress : Text; name : Text };
  };

  /// One recorded admin action. `at` is canister time in nanoseconds.
  public type AuditEntry = {
    at : Int;
    by : Principal;
    action : AuditAction;
    target : AuditTarget;
    reason : Text;
  };

  public type SubmitReceipt = {
    accepted : Nat;
    at : Int;
  };

  public type MinerView = {
    btcAddress : Text;
    name : Text;
    owner : Principal;
    userAgent : ?Text;
    sessionId : ?Text;
    sessionStartedAt : ?Int;
    bestDifficulty : Nat;
    hashrateHs : Nat;
    deviceCount : Nat;
    active : Bool;
    /// True when an admin has paused this worker. A paused worker rejects new pushes.
    paused : Bool;
    firstSeen : Int;
    lastSeen : Int;
  };

  /// Live pool. Hashrate sums miners heard from in the last three minutes.
  /// `paused` means the canister is refusing pushes.
  public type PoolStats = {
    minerCount : Nat;
    activeMinerCount : Nat;
    addressCount : Nat;
    totalHashrateHs : Nat;
    paused : Bool;
    asOf : Int;
  };

  public type AddressStats = {
    btcAddress : Text;
    minerCount : Nat;
    activeMinerCount : Nat;
    totalHashrateHs : Nat;
    bestDifficulty : Nat;
    asOf : Int;
  };

  public type Remote = {
    var nextIntentId : Nat;
  };

  public type ControllerError = {
    #anonymous;
    #tooManyControllers;
    #anonymousController;
    #duplicateController;
  };

  public type IntentStatus = {
    #pending;
    #ok;
    #failed : Text;
    #expired;
  };

  public type Intent = {
    id : Nat;
    btcAddress : Text;
    name : Text;
    owner : Principal;
    requester : Principal;
    createdAt : Int;
    expiresAt : Int;
    var status : IntentStatus;
  };

  public type IntentView = {
    id : Nat;
    btcAddress : Text;
    name : Text;
    requester : Principal;
    createdAt : Int;
    expiresAt : Int;
    status : IntentStatus;
  };

  public type EnqueueError = {
    #anonymous;
    #unknownMiner;
    #notController;
    #busy;
  };

  public type AckResult = {
    #ok;
    #failed : Text;
  };

  public type AckError = {
    #anonymous;
    #unknownIntent;
    #notOwner;
    #notPending;
    #emptyReason;
    #reasonTooLong;
  };
};
