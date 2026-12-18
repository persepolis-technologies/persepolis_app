import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Queue "mo:core/Queue";
import Set "mo:core/Set";

module {
  type HashratePoint = {
    at : Int;
    hashrateHs : Nat;
  };

  type MinerKey = {
    btcAddress : Text;
    name : Text;
  };

  type Miner = {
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

  type AuditEntry = {
    at : Int;
    by : Principal;
    action : { #pause; #resume; #remove };
    target : {
      #canister;
      #miner : { btcAddress : Text; name : Text };
    };
    reason : Text;
  };

  type Control = {
    var ownerRecorded : Bool;
    var owner : ?Principal;
    var canisterPaused : Bool;
  };

  type FoundBlock = {
    height : Nat;
    btcAddress : Text;
    name : Text;
    sessionId : ?Text;
    foundAt : Int;
  };

  type IntentStatus = {
    #pending;
    #ok;
    #failed : Text;
    #expired;
  };

  type Intent = {
    id : Nat;
    btcAddress : Text;
    name : Text;
    owner : Principal;
    requester : Principal;
    createdAt : Int;
    expiresAt : Int;
    var status : IntentStatus;
  };

  type Remote = {
    var nextIntentId : Nat;
  };

  type OldActor = {
    miners : Map.Map<MinerKey, Miner>;
    admins : Set.Set<Principal>;
    pausedMiners : Set.Set<MinerKey>;
    control : Control;
    auditLog : Queue.Queue<AuditEntry>;
    blocks : Map.Map<Nat, FoundBlock>;
  };

  type NewActor = {
    miners : Map.Map<MinerKey, Miner>;
    admins : Set.Set<Principal>;
    pausedMiners : Set.Set<MinerKey>;
    control : Control;
    auditLog : Queue.Queue<AuditEntry>;
    blocks : Map.Map<Nat, FoundBlock>;
    controllers : Map.Map<Principal, [Principal]>;
    intents : Map.Map<MinerKey, Intent>;
    remote : Remote;
  };

  public func migration(old : OldActor) : NewActor {
    {
      miners = old.miners;
      admins = old.admins;
      pausedMiners = old.pausedMiners;
      control = old.control;
      auditLog = old.auditLog;
      blocks = old.blocks;
      controllers = Map.empty();
      intents = Map.empty();
      remote = { var nextIntentId = 1 };
    };
  };
};
