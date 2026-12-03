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
    samples : Queue.Queue<HashratePoint>;
  };

  /// What an Umbrel sends for one Public Pool worker.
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
};
