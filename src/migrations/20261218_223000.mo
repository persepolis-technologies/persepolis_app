import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Queue "mo:core/Queue";
import Set "mo:core/Set";
import MinerKey "../MinerKey";

module {
  type HashratePoint = {
    at : Int;
    hashrateHs : Nat;
  };

  type MinerKey = {
    btcAddress : Text;
    name : Text;
  };

  type OldMiner = {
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
    var deviceCount : Nat;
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
    miners : Map.Map<MinerKey, OldMiner>;
    admins : Set.Set<Principal>;
    pausedMiners : Set.Set<MinerKey>;
    control : Control;
    auditLog : Queue.Queue<AuditEntry>;
    blocks : Map.Map<Nat, FoundBlock>;
    controllers : Map.Map<Principal, [Principal]>;
    intents : Map.Map<MinerKey, Intent>;
    remote : Remote;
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
    let miners = Map.empty<MinerKey, Miner>();
    for ((key, miner) in old.miners.entries()) {
      miners.add(
        MinerKey.compare,
        key,
        {
          btcAddress = miner.btcAddress;
          name = miner.name;
          owner = miner.owner;
          var userAgent = miner.userAgent;
          var sessionId = miner.sessionId;
          var sessionStartedAt = miner.sessionStartedAt;
          var bestDifficulty = miner.bestDifficulty;
          firstSeen = miner.firstSeen;
          var lastSeen = miner.lastSeen;
          var hashrateHs = miner.hashrateHs;
          var deviceCount = 1;
          samples = miner.samples;
        },
      );
    };
    {
      miners;
      admins = old.admins;
      pausedMiners = old.pausedMiners;
      control = old.control;
      auditLog = old.auditLog;
      blocks = old.blocks;
      controllers = old.controllers;
      intents = old.intents;
      remote = old.remote;
    };
  };
};
