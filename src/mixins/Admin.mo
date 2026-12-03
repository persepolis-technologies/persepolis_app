import Iter "mo:core/Iter";
import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Queue "mo:core/Queue";
import Result "mo:core/Result";
import Set "mo:core/Set";
import Time "mo:core/Time";
import BtcAddress "../lib/BtcAddress";
import MinerKey "../MinerKey";
import Limits "../limits";
import Types "../types";

mixin (
  miners : Map.Map<MinerKey.MinerKey, Types.Miner>,
  admins : Set.Set<Principal>,
  pausedMiners : Set.Set<MinerKey.MinerKey>,
  control : Types.Control,
  auditLog : Queue.Queue<Types.AuditEntry>,
) {
  func isAdmin(caller : Principal) : Bool {
    not caller.isAnonymous() and admins.contains(caller);
  };

  func isOwner(caller : Principal) : Bool {
    switch (control.owner) {
      case (?principal) { caller == principal };
      case null false;
    };
  };

  func rejectUnlessAdmin(caller : Principal) : ?Types.AdminError {
    if (isAdmin(caller)) null else ?#notAdmin;
  };

  func adminKey(btcAddress : Text, name : Text) : MinerKey.MinerKey = {
    btcAddress = BtcAddress.lookup(btcAddress);
    name;
  };

  func checkReason(reason : Text) : ?Types.AdminError {
    if (reason.size() == 0) return ?#emptyReason;
    if (reason.size() > Limits.maxReasonChars) return ?#reasonTooLong;
    null;
  };

  func record(caller : Principal, action : Types.AuditAction, target : Types.AuditTarget, reason : Text) {
    auditLog.pushBack({
      at = Time.now();
      by = caller;
      action;
      target;
      reason;
    });
    if (auditLog.size() > Limits.maxAuditEntries) {
      ignore auditLog.popFront();
    };
  };

  public shared ({ caller }) func removeMiner(btcAddress : Text, name : Text, reason : Text) : async Result.Result<(), Types.AdminError> {
    if (not isOwner(caller)) {
      return #err(#notOwner);
    };
    switch (checkReason(reason)) {
      case (?error) return #err(error);
      case null {};
    };
    let key = adminKey(btcAddress, name);
    switch (miners.take(key)) {
      case null { #err(#unknownMiner) };
      case (?_) {
        record(caller, #remove, #miner(key), reason);
        #ok(());
      };
    };
  };

  public shared ({ caller }) func pauseMiner(btcAddress : Text, name : Text, action : Types.Pause, reason : Text) : async Result.Result<(), Types.AdminError> {
    switch (rejectUnlessAdmin(caller)) {
      case (?error) return #err(error);
      case null {};
    };
    switch (checkReason(reason)) {
      case (?error) return #err(error);
      case null {};
    };
    let key = adminKey(btcAddress, name);
    switch (action) {
      case (#pause) {
        switch (miners.get(key)) {
          case null { #err(#unknownMiner) };
          case (?_) {
            pausedMiners.add(key);
            record(caller, #pause, #miner(key), reason);
            #ok(());
          };
        };
      };
      case (#resume) {
        pausedMiners.remove(key);
        record(caller, #resume, #miner(key), reason);
        #ok(());
      };
    };
  };

  public shared ({ caller }) func pauseCanister(action : Types.Pause, reason : Text) : async Result.Result<(), Types.AdminError> {
    switch (rejectUnlessAdmin(caller)) {
      case (?error) return #err(error);
      case null {};
    };
    switch (checkReason(reason)) {
      case (?error) return #err(error);
      case null {};
    };
    let auditAction = if (action == #pause) { #pause } else { #resume };
    control.canisterPaused := action == #pause;
    record(caller, auditAction, #canister, reason);
    #ok(());
  };

  public shared query ({ caller }) func getAdmins() : async Result.Result<[Principal], Types.AdminError> {
    switch (rejectUnlessAdmin(caller)) {
      case (?error) { #err(error) };
      case null { #ok(admins.values().toArray()) };
    };
  };

  public shared query ({ caller }) func getAuditLog() : async Result.Result<[Types.AuditEntry], Types.AdminError> {
    switch (rejectUnlessAdmin(caller)) {
      case (?error) { #err(error) };
      case null { #ok(auditLog.values().toArray()) };
    };
  };
};
