import List "mo:core/List";
import Map "mo:core/Map";
import Principal "mo:core/Principal";
import Result "mo:core/Result";
import Set "mo:core/Set";
import Text "mo:core/Text";
import Time "mo:core/Time";
import BtcAddress "../lib/BtcAddress";
import MinerKey "../MinerKey";
import Limits "../limits";
import Samples "../lib/Samples";
import Types "../types";

mixin (
  miners : Map.Map<MinerKey.MinerKey, Types.Miner>,
  controllers : Map.Map<Principal, [Principal]>,
  intents : Map.Map<MinerKey.MinerKey, Types.Intent>,
  remote : Types.Remote,
) {
  func remoteKey(btcAddress : Text, name : Text) : MinerKey.MinerKey = {
    btcAddress = BtcAddress.lookup(btcAddress);
    name;
  };

  func listed(owner : Principal, caller : Principal) : Bool {
    switch (controllers.get(owner)) {
      case null false;
      case (?list) {
        for (principal in list.values()) {
          if (principal == caller) return true;
        };
        false;
      };
    };
  };

  func expire(intent : Types.Intent, now : Int) {
    switch (intent.status) {
      case (#pending) {
        if (now >= intent.expiresAt) {
          intent.status := #expired;
        };
      };
      case (_) {};
    };
  };

  // pullIntents is a query, so it cannot record this. Do it when pairing changes
  // or when a new reboot would otherwise be refused as busy.
  func dropUnpaired(intent : Types.Intent) {
    switch (intent.status) {
      case (#pending) {
        if (not listed(intent.owner, intent.requester)) {
          intent.status := #failed("pairing removed");
        };
      };
      case (_) {};
    };
  };

  func settle(intent : Types.Intent, now : Int) {
    expire(intent, now);
    dropUnpaired(intent);
  };

  func viewStatus(intent : Types.Intent, now : Int) : Types.IntentStatus {
    switch (intent.status) {
      case (#pending) {
        if (now >= intent.expiresAt) #expired else #pending;
      };
      case (status) status;
    };
  };

  func intentView(intent : Types.Intent, now : Int) : Types.IntentView = {
    id = intent.id;
    btcAddress = intent.btcAddress;
    name = intent.name;
    requester = intent.requester;
    createdAt = intent.createdAt;
    expiresAt = intent.expiresAt;
    status = viewStatus(intent, now);
  };

  public shared ({ caller }) func setControllers(principals : [Principal]) : async Result.Result<(), Types.ControllerError> {
    if (caller.isAnonymous()) {
      return #err(#anonymous);
    };
    if (principals.size() > Limits.maxControllers) {
      return #err(#tooManyControllers);
    };
    let seen = Set.empty<Principal>();
    for (principal in principals.values()) {
      if (principal.isAnonymous()) {
        return #err(#anonymousController);
      };
      if (seen.contains(principal)) {
        return #err(#duplicateController);
      };
      seen.add(principal);
    };
    controllers.remove(caller);
    if (principals.size() > 0) {
      controllers.add(caller, principals);
    };
    let now = Time.now();
    for ((_, intent) in intents.entries()) {
      if (intent.owner == caller) {
        settle(intent, now);
      };
    };
    #ok(());
  };

  public shared query ({ caller }) func getControllers() : async [Principal] {
    switch (controllers.get(caller)) {
      case null [];
      case (?list) list;
    };
  };

  public shared query ({ caller }) func canControl(btcAddress : Text, name : Text) : async Bool {
    if (caller.isAnonymous()) return false;
    let now = Time.now();
    switch (miners.get(remoteKey(btcAddress, name))) {
      case null false;
      case (?miner) {
        if (not Samples.withinRetention(miner.lastSeen, now)) {
          false;
        } else {
          listed(miner.owner, caller);
        };
      };
    };
  };

  public shared ({ caller }) func enqueueReboot(btcAddress : Text, name : Text) : async Result.Result<Types.IntentView, Types.EnqueueError> {
    if (caller.isAnonymous()) {
      return #err(#anonymous);
    };
    let now = Time.now();
    let key = remoteKey(btcAddress, name);
    switch (miners.get(key)) {
      case null #err(#unknownMiner);
      case (?miner) {
        if (not Samples.withinRetention(miner.lastSeen, now)) {
          return #err(#unknownMiner);
        };
        if (not listed(miner.owner, caller)) {
          return #err(#notController);
        };
        switch (intents.get(key)) {
          case (?existing) {
            settle(existing, now);
            switch (existing.status) {
              case (#pending) return #err(#busy);
              case (_) intents.remove(key);
            };
          };
          case null {};
        };
        let intent : Types.Intent = {
          id = remote.nextIntentId;
          btcAddress = miner.btcAddress;
          name = miner.name;
          owner = miner.owner;
          requester = caller;
          createdAt = now;
          expiresAt = now + Limits.intentTtlNs;
          var status = #pending;
        };
        remote.nextIntentId += 1;
        intents.add(key, intent);
        #ok(intentView(intent, now));
      };
    };
  };

  public shared query ({ caller }) func pullIntents() : async [Types.IntentView] {
    if (caller.isAnonymous()) {
      return [];
    };
    let now = Time.now();
    let views = List.empty<Types.IntentView>();
    for ((_, intent) in intents.entries()) {
      if (intent.owner != caller) continue;
      switch (viewStatus(intent, now)) {
        case (#pending) {
          if (listed(intent.owner, intent.requester)) {
            views.add(intentView(intent, now));
          };
        };
        case (_) {};
      };
    };
    views.toArray();
  };

  public shared ({ caller }) func ackIntent(id : Nat, result : Types.AckResult) : async Result.Result<Types.IntentView, Types.AckError> {
    if (caller.isAnonymous()) {
      return #err(#anonymous);
    };
    switch (result) {
      case (#failed(reason)) {
        if (reason.size() == 0) return #err(#emptyReason);
        if (reason.size() > Limits.maxIntentReasonChars) return #err(#reasonTooLong);
      };
      case (#ok) {};
    };
    let now = Time.now();
    for ((_, intent) in intents.entries()) {
      if (intent.id != id) continue;
      if (intent.owner != caller) {
        return #err(#notOwner);
      };
      settle(intent, now);
      switch (intent.status) {
        case (#pending) {
          intent.status := switch (result) {
            case (#ok) #ok;
            case (#failed(reason)) #failed(reason);
          };
          return #ok(intentView(intent, now));
        };
        case (_) return #err(#notPending);
      };
    };
    #err(#unknownIntent);
  };

  public shared query ({ caller }) func getIntent(btcAddress : Text, name : Text) : async ?Types.IntentView {
    if (caller.isAnonymous()) return null;
    let now = Time.now();
    let key = remoteKey(btcAddress, name);
    switch (intents.get(key)) {
      case null null;
      case (?intent) {
        if (caller != intent.owner and caller != intent.requester and not listed(intent.owner, caller)) {
          null;
        } else {
          ?intentView(intent, now);
        };
      };
    };
  };
};
