import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Queue "mo:core/Queue";
import Set "mo:core/Set";

module {
  type OldActor = {};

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

  type NewActor = {
    miners : Map.Map<MinerKey, Miner>;
    admins : Set.Set<Principal>;
    pausedMiners : Set.Set<MinerKey>;
    control : {
      var ownerRecorded : Bool;
      var owner : ?Principal;
      var canisterPaused : Bool;
    };
    auditLog : Queue.Queue<AuditEntry>;
  };

  public func migration(_old : OldActor) : NewActor {
    {
      miners = Map.empty();
      admins = Set.empty();
      pausedMiners = Set.empty();
      control = {
        var ownerRecorded = false;
        var owner = null;
        var canisterPaused = false;
      };
      auditLog = Queue.empty();
    };
  };
};
