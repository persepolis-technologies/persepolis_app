import Iter "mo:core/Iter";
import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Result "mo:core/Result";
import Set "mo:core/Set";
import MinerKey "../MinerKey";
import Types "../types";

mixin (
  miners : Map.Map<MinerKey.MinerKey, Types.Miner>,
  admins : Set.Set<Principal>,
  pausedMiners : Set.Set<MinerKey.MinerKey>,
  control : Types.Control,
) {
  func isAdmin(caller : Principal) : Bool {
    not caller.isAnonymous() and admins.contains(caller);
  };

  func rejectUnlessAdmin(caller : Principal) : ?Types.AdminError {
    if (isAdmin(caller)) null else ?#notAdmin;
  };

  public shared ({ caller }) func removeMiner(btcAddress : Text, name : Text) : async Result.Result<(), Types.AdminError> {
    switch (rejectUnlessAdmin(caller)) {
      case (?error) return #err(error);
      case null {};
    };
    switch (miners.take({ btcAddress; name })) {
      case null { #err(#unknownMiner) };
      case (?_) { #ok(()) };
    };
  };

  public shared ({ caller }) func pauseMiner(btcAddress : Text, name : Text, action : Types.Pause) : async Result.Result<(), Types.AdminError> {
    switch (rejectUnlessAdmin(caller)) {
      case (?error) return #err(error);
      case null {};
    };
    let key : MinerKey.MinerKey = { btcAddress; name };
    switch (action) {
      case (#pause) {
        switch (miners.get(key)) {
          case null { #err(#unknownMiner) };
          case (?_) {
            pausedMiners.add(key);
            #ok(());
          };
        };
      };
      case (#resume) {
        pausedMiners.remove(key);
        #ok(());
      };
    };
  };

  public shared ({ caller }) func pauseCanister(action : Types.Pause) : async Result.Result<(), Types.AdminError> {
    switch (rejectUnlessAdmin(caller)) {
      case (?error) return #err(error);
      case null {};
    };
    control.canisterPaused := action == #pause;
    #ok(());
  };

  public shared query ({ caller }) func getAdmins() : async Result.Result<[Principal], Types.AdminError> {
    switch (rejectUnlessAdmin(caller)) {
      case (?error) { #err(error) };
      case null { #ok(admins.values().toArray()) };
    };
  };
};
