import List "mo:core/List";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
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
import Types "../types";

mixin (
  miners : Map.Map<MinerKey.MinerKey, Types.Miner>,
  pausedMiners : Set.Set<MinerKey.MinerKey>,
  control : Types.Control,
) {
  /// A value stored before the cap still has to decode in agent-js.
  func publishedDifficulty(value : Nat) : Nat {
    Nat.min(value, Limits.maxBestDifficulty);
  };

  func storedKey(btcAddress : Text, name : Text) : MinerKey.MinerKey = {
    btcAddress = BtcAddress.lookup(btcAddress);
    name;
  };

  func recordSample(samples : Queue.Queue<Types.HashratePoint>, now : Int, hashrateHs : Nat) {
    switch (samples.peekBack()) {
      case (?last) {
        if (now - last.at < Limits.minuteNs) {
          ignore samples.popBack();
        };
      };
      case null {};
    };
    samples.pushBack({ at = now; hashrateHs });
    trimSamples(samples, now);
  };

  func withinRetention(at : Int, now : Int) : Bool {
    now - at <= Limits.retentionNs;
  };

  func trimSamples(samples : Queue.Queue<Types.HashratePoint>, now : Int) {
    loop {
      switch (samples.peekFront()) {
        case null return;
        case (?oldest) {
          if (samples.size() <= Limits.maxSamples and withinRetention(oldest.at, now)) {
            return;
          };
          ignore samples.popFront();
        };
      };
    };
  };

  func prune(now : Int) {
    let stale = List.empty<MinerKey.MinerKey>();
    for ((key, miner) in miners.entries()) {
      if (withinRetention(miner.lastSeen, now)) {
        trimSamples(miner.samples, now);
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
        recordSample(miner.samples, now, report.hashrateHs);
      };
      case null {
        let samples = Queue.empty<Types.HashratePoint>();
        recordSample(samples, now, report.hashrateHs);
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

  public query func poolStats() : async Types.PoolStats {
    let now = Time.now();
    var minerCount = 0;
    var activeMinerCount = 0;
    var totalHashrateHs = 0;
    let addresses = Set.empty<Text>();
    for ((_, miner) in miners.entries()) {
      if (not withinRetention(miner.lastSeen, now)) {
        continue;
      };
      minerCount += 1;
      addresses.add(miner.btcAddress);
      if (isActive(miner.lastSeen, now)) {
        activeMinerCount += 1;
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
      if (miner.btcAddress == wanted and withinRetention(miner.lastSeen, now)) {
        minerCount += 1;
        bestDifficulty := Nat.max(bestDifficulty, publishedDifficulty(miner.bestDifficulty));
        if (isActive(miner.lastSeen, now)) {
          activeMinerCount += 1;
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
      if (withinRetention(miner.lastSeen, now)) {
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
        if (withinRetention(miner.lastSeen, now)) {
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
        if (not withinRetention(miner.lastSeen, now)) {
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
};
