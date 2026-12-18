import Array "mo:core/Array";
import List "mo:core/List";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Order "mo:core/Order";
import Principal "mo:core/Principal";
import Queue "mo:core/Queue";
import Result "mo:core/Result";
import Set "mo:core/Set";
import Text "mo:core/Text";
import Time "mo:core/Time";
import BtcAddress "../lib/BtcAddress";
import Validate "../lib/Validate";
import MinerKey "../MinerKey";
import Limits "../limits";
import Samples "../lib/Samples";
import Types "../types";

mixin (
  miners : Map.Map<MinerKey.MinerKey, Types.Miner>,
  pausedMiners : Set.Set<MinerKey.MinerKey>,
  control : Types.Control,
  blocks : Map.Map<Nat, Types.FoundBlock>,
) {
  /// A value stored before the cap still has to decode in agent-js.
  func publishedDifficulty(value : Nat) : Nat {
    Nat.min(value, Limits.maxBestDifficulty);
  };

  func storedKey(btcAddress : Text, name : Text) : MinerKey.MinerKey = {
    btcAddress = BtcAddress.lookup(btcAddress);
    name;
  };

  func prune(now : Int) {
    let stale = List.empty<MinerKey.MinerKey>();
    for ((key, miner) in miners.entries()) {
      if (Samples.withinRetention(miner.lastSeen, now)) {
        Samples.trimSamples(miner.samples, now);
      } else {
        stale.add(key);
      };
    };
    for (key in stale.values()) {
      miners.remove(key);
    };
  };

  func applyReport(caller : Principal, report : Validate.CheckedReport, now : Int) {
    let key : MinerKey.MinerKey = {
      btcAddress = report.btcAddress;
      name = report.name;
    };

    switch (miners.get(key)) {
      case (?miner) {
        if (miner.owner != caller) return;
        switch (report.userAgent) {
          case (?agent) miner.userAgent := ?agent;
          case null {};
        };
        switch (report.sessionId) {
          case (?id) miner.sessionId := ?id;
          case null {};
        };
        switch (report.sessionStartedAt) {
          case (?started) miner.sessionStartedAt := ?started;
          case null {};
        };
        miner.bestDifficulty := Nat.min(
          Limits.maxBestDifficulty,
          Nat.max(miner.bestDifficulty, report.bestDifficulty),
        );
        miner.lastSeen := now;
        miner.hashrateHs := report.hashrateHs;
        miner.deviceCount := report.deviceCount;
        Samples.recordSample(miner.samples, now, report.hashrateHs);
      };
      case null {
        let samples = Queue.empty<Types.HashratePoint>();
        Samples.recordSample(samples, now, report.hashrateHs);
        miners.add(
          key,
          {
            btcAddress = report.btcAddress;
            name = report.name;
            owner = caller;
            var userAgent = report.userAgent;
            var sessionId = report.sessionId;
            var sessionStartedAt = report.sessionStartedAt;
            var bestDifficulty = report.bestDifficulty;
            firstSeen = now;
            var lastSeen = now;
            var hashrateHs = report.hashrateHs;
            var deviceCount = report.deviceCount;
            samples;
          },
        );
      };
    };
  };

  func isActive(lastSeen : Int, now : Int) : Bool {
    now - lastSeen <= Limits.activeWindowNs;
  };

  func toView(miner : Types.Miner, now : Int) : Types.MinerView = {
    btcAddress = miner.btcAddress;
    name = miner.name;
    owner = miner.owner;
    userAgent = miner.userAgent;
    sessionId = miner.sessionId;
    sessionStartedAt = miner.sessionStartedAt;
    bestDifficulty = publishedDifficulty(miner.bestDifficulty);
    hashrateHs = miner.hashrateHs;
    deviceCount = miner.deviceCount;
    active = isActive(miner.lastSeen, now);
    paused = pausedMiners.contains({
      btcAddress = miner.btcAddress;
      name = miner.name;
    });
    firstSeen = miner.firstSeen;
    lastSeen = miner.lastSeen;
  };

  public shared ({ caller }) func submitReports(reports : [Types.Report]) : async Result.Result<Types.SubmitReceipt, Types.SubmitError> {
    if (caller.isAnonymous()) {
      return #err(#anonymous);
    };
    if (control.canisterPaused) {
      return #err(#canisterPaused);
    };
    if (reports.size() == 0) {
      return #err(#emptyBatch);
    };
    if (reports.size() > Limits.maxReports) {
      return #err(#tooManyReports);
    };

    let now = Time.now();
    let checked = List.empty<Validate.CheckedReport>();
    let seen = Set.empty<MinerKey.MinerKey>();
    var index = 0;
    for (report in reports.values()) {
      switch (Validate.checkReport(report, now)) {
        case (#err(problem)) {
          return #err(#invalidReport({ index; problem }));
        };
        case (#ok(item)) {
          let key : MinerKey.MinerKey = {
            btcAddress = item.btcAddress;
            name = item.name;
          };
          if (seen.contains(key)) {
            return #err(#invalidReport({ index; problem = #duplicateMiner }));
          };
          seen.add(key);
          checked.add(item);
        };
      };
      index += 1;
    };

    prune(now);

    index := 0;
    for (report in checked.values()) {
      let key : MinerKey.MinerKey = {
        btcAddress = report.btcAddress;
        name = report.name;
      };
      switch (miners.get(key)) {
        case (?miner) {
          if (miner.owner != caller) {
            return #err(#notOwner({ index }));
          };
        };
        case null {};
      };
      if (pausedMiners.contains(key)) {
        return #err(#minerPaused({ index }));
      };
      index += 1;
    };

    for (report in checked.values()) {
      applyReport(caller, report, now);
    };
    #ok({
      accepted = reports.size();
      at = now;
    });
  };

  /// `#owner` when this caller has a miner at the address.
  /// `#other` when miners are stored there for someone else.
  /// `#none` when the address is not stored.
  func addressOwner(caller : Principal, btcAddress : Text) : {
    #owner;
    #other;
    #none;
  } {
    var other = false;
    for ((_, miner) in miners.entries()) {
      if (miner.btcAddress == btcAddress) {
        if (miner.owner == caller) return #owner;
        other := true;
      };
    };
    if (other) { #other } else { #none };
  };

  func sameAddress(stored : Types.FoundBlock, block : Validate.CheckedBlock) : Bool {
    stored.btcAddress == block.btcAddress;
  };

  func toBlock(block : Types.FoundBlock) : Types.BlockView = {
    height = block.height;
    btcAddress = block.btcAddress;
    name = block.name;
    sessionId = block.sessionId;
    foundAt = block.foundAt;
  };

  func newestFirst(a : Types.BlockView, b : Types.BlockView) : Order.Order {
    Nat.compare(b.height, a.height);
  };

  /// Records Bitcoin blocks found on the caller's Public Pool.
  /// The same height and address can be pushed again. A new worker name on
  /// that address replaces the stored name and keeps the original time.
  /// A different address at that height is rejected, and nothing in the batch
  /// is written. Blocks are not removed when the worker falls out of the
  /// 30-day window.
  public shared ({ caller }) func submitBlocks(reports : [Types.BlockReport]) : async Result.Result<Types.SubmitReceipt, Types.SubmitBlocksError> {
    if (caller.isAnonymous()) {
      return #err(#anonymous);
    };
    if (control.canisterPaused) {
      return #err(#canisterPaused);
    };
    if (reports.size() == 0) {
      return #err(#emptyBatch);
    };
    if (reports.size() > Limits.maxBlocks) {
      return #err(#tooManyBlocks);
    };

    let now = Time.now();
    let checked = List.empty<Validate.CheckedBlock>();
    let seen = Set.empty<Nat>();
    var index = 0;
    for (report in reports.values()) {
      switch (Validate.checkBlock(report)) {
        case (#err(problem)) {
          return #err(#invalidBlock({ index; problem }));
        };
        case (#ok(item)) {
          if (seen.contains(item.height)) {
            return #err(#invalidBlock({ index; problem = #duplicateBlock }));
          };
          seen.add(item.height);
          checked.add(item);
        };
      };
      index += 1;
    };

    prune(now);

    index := 0;
    for (block in checked.values()) {
      switch (addressOwner(caller, block.btcAddress)) {
        case (#none) return #err(#unknownAddress({ index }));
        case (#other) return #err(#notOwner({ index }));
        case (#owner) {};
      };
      switch (blocks.get(block.height)) {
        case (?stored) {
          if (not sameAddress(stored, block)) {
            return #err(#blockConflict({ index }));
          };
        };
        case null {};
      };
      index += 1;
    };

    for (block in checked.values()) {
      switch (blocks.get(block.height)) {
        case (?stored) {
          if (stored.name != block.name) {
            ignore blocks.replace(
              block.height,
              {
                height = stored.height;
                btcAddress = stored.btcAddress;
                name = block.name;
                sessionId = block.sessionId;
                foundAt = stored.foundAt;
              },
            );
          };
        };
        case null {
          blocks.add(
            block.height,
            {
              height = block.height;
              btcAddress = block.btcAddress;
              name = block.name;
              sessionId = block.sessionId;
              foundAt = now;
            },
          );
        };
      };
    };
    #ok({
      accepted = reports.size();
      at = now;
    });
  };

  public query func poolStats() : async Types.PoolStats {
    let now = Time.now();
    var minerCount = 0;
    var activeMinerCount = 0;
    var totalHashrateHs = 0;
    let addresses = Set.empty<Text>();
    for ((_, miner) in miners.entries()) {
      if (not Samples.withinRetention(miner.lastSeen, now)) {
        continue;
      };
      minerCount += miner.deviceCount;
      addresses.add(miner.btcAddress);
      if (isActive(miner.lastSeen, now)) {
        activeMinerCount += miner.deviceCount;
        totalHashrateHs += miner.hashrateHs;
      };
    };
    {
      minerCount;
      activeMinerCount;
      addressCount = addresses.size();
      totalHashrateHs;
      paused = control.canisterPaused;
      asOf = now;
    };
  };

  public query func addressStats(btcAddress : Text) : async Types.AddressStats {
    let now = Time.now();
    let wanted = BtcAddress.lookup(btcAddress);
    var minerCount = 0;
    var activeMinerCount = 0;
    var totalHashrateHs = 0;
    var bestDifficulty = 0;
    for ((_, miner) in miners.entries()) {
      if (miner.btcAddress == wanted and Samples.withinRetention(miner.lastSeen, now)) {
        minerCount += miner.deviceCount;
        bestDifficulty := Nat.max(bestDifficulty, publishedDifficulty(miner.bestDifficulty));
        if (isActive(miner.lastSeen, now)) {
          activeMinerCount += miner.deviceCount;
          totalHashrateHs += miner.hashrateHs;
        };
      };
    };
    {
      btcAddress;
      minerCount;
      activeMinerCount;
      totalHashrateHs;
      bestDifficulty;
      asOf = now;
    };
  };

  public query func getMiners() : async [Types.MinerView] {
    let now = Time.now();
    let views = List.empty<Types.MinerView>();
    for ((_, miner) in miners.entries()) {
      if (Samples.withinRetention(miner.lastSeen, now)) {
        views.add(toView(miner, now));
      };
    };
    views.toArray();
  };

  public query func getMiner(btcAddress : Text, name : Text) : async ?Types.MinerView {
    let now = Time.now();
    switch (miners.get(storedKey(btcAddress, name))) {
      case null null;
      case (?miner) {
        if (Samples.withinRetention(miner.lastSeen, now)) {
          ?toView(miner, now);
        } else {
          null;
        };
      };
    };
  };

  public query func hashrateHistory(btcAddress : Text, name : Text, since : ?Int) : async ?[Types.HashratePoint] {
    let now = Time.now();
    let cutoff = now - Limits.retentionNs;
    switch (miners.get(storedKey(btcAddress, name))) {
      case null null;
      case (?miner) {
        if (not Samples.withinRetention(miner.lastSeen, now)) {
          return null;
        };
        let start = switch (since) {
          case null cutoff;
          case (?asked) {
            if (asked > cutoff) asked else cutoff;
          };
        };
        let kept = List.empty<Types.HashratePoint>();
        for (point in miner.samples.values()) {
          if (point.at >= start) {
            kept.add(point);
          };
        };
        ?kept.toArray();
      };
    };
  };

  public query func getBlocks() : async [Types.BlockView] {
    let views = List.empty<Types.BlockView>();
    for ((_, block) in blocks.entries()) {
      views.add(toBlock(block));
    };
    Array.sort(views.toArray(), newestFirst);
  };

  public query func getBlocksByAddress(btcAddress : Text) : async [Types.BlockView] {
    let wanted = BtcAddress.lookup(btcAddress);
    let views = List.empty<Types.BlockView>();
    for ((_, block) in blocks.entries()) {
      if (block.btcAddress == wanted) {
        views.add(toBlock(block));
      };
    };
    Array.sort(views.toArray(), newestFirst);
  };
};
