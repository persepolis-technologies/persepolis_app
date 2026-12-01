import List "mo:core/List";
import Map "mo:core/Map";
import Nat "mo:core/Nat";
import Principal "mo:core/Principal";
import Queue "mo:core/Queue";
import Result "mo:core/Result";
import Set "mo:core/Set";
import Text "mo:core/Text";
import Time "mo:core/Time";
import MinerKey "../MinerKey";
import Limits "../limits";
import Types "../types";

mixin (
  miners : Map.Map<MinerKey.MinerKey, Types.Miner>,
  pausedMiners : Set.Set<MinerKey.MinerKey>,
  control : Types.Control,
) {
  func cleanOptional(value : ?Text, max : Nat) : { #ok : ?Text; #tooLong } {
    switch (value) {
      case null { #ok(null) };
      case (?text) {
        if (text.size() == 0) { #ok(null) } else if (text.size() > max) {
          #tooLong;
        } else {
          #ok(?text);
        };
      };
    };
  };

  func checkReport(index : Nat, report : Types.Report) : ?Types.SubmitError {
    if (report.name.size() == 0) {
      return ?#invalidReport({ index; problem = #emptyName });
    };
    if (report.name.size() > Limits.maxNameChars) {
      return ?#invalidReport({ index; problem = #nameTooLong });
    };
    if (report.btcAddress.size() == 0) {
      return ?#invalidReport({ index; problem = #emptyAddress });
    };
    if (report.btcAddress.size() > Limits.maxAddressChars) {
      return ?#invalidReport({ index; problem = #addressTooLong });
    };
    if (report.hashrateHs > Limits.maxHashrateHs) {
      return ?#invalidReport({ index; problem = #hashrateTooHigh });
    };
    switch (cleanOptional(report.userAgent, Limits.maxUserAgentChars)) {
      case (#tooLong) {
        return ?#invalidReport({ index; problem = #userAgentTooLong });
      };
      case (#ok(_)) {};
    };
    switch (cleanOptional(report.sessionId, Limits.maxSessionChars)) {
      case (#tooLong) {
        return ?#invalidReport({ index; problem = #sessionTooLong });
      };
      case (#ok(_)) {};
    };
    null;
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

  func applyReport(caller : Principal, report : Types.Report, now : Int) {
    let userAgent = switch (cleanOptional(report.userAgent, Limits.maxUserAgentChars)) {
      case (#ok(value)) value;
      case (#tooLong) null;
    };
    let sessionId = switch (cleanOptional(report.sessionId, Limits.maxSessionChars)) {
      case (#ok(value)) value;
      case (#tooLong) null;
    };
    let key : MinerKey.MinerKey = {
      btcAddress = report.btcAddress;
      name = report.name;
    };

    switch (miners.get(key)) {
      case (?miner) {
        if (miner.owner != caller) return;
        switch (userAgent) {
          case (?agent) miner.userAgent := ?agent;
          case null {};
        };
        switch (sessionId) {
          case (?id) miner.sessionId := ?id;
          case null {};
        };
        switch (report.sessionStartedAt) {
          case (?started) miner.sessionStartedAt := ?started;
          case null {};
        };
        miner.bestDifficulty := Nat.max(miner.bestDifficulty, report.bestDifficulty);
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
            var userAgent = userAgent;
            var sessionId = sessionId;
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
    bestDifficulty = miner.bestDifficulty;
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
    if (reports.size() > Limits.maxReports) {
      return #err(#tooManyReports);
    };

    var index = 0;
    for (report in reports.values()) {
      switch (checkReport(index, report)) {
        case (?error) return #err(error);
        case null {};
      };
      index += 1;
    };

    let now = Time.now();
    prune(now);

    index := 0;
    for (report in reports.values()) {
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

    for (report in reports.values()) {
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
    var minerCount = 0;
    var activeMinerCount = 0;
    var totalHashrateHs = 0;
    var bestDifficulty = 0;
    for ((_, miner) in miners.entries()) {
      if (miner.btcAddress == btcAddress and withinRetention(miner.lastSeen, now)) {
        minerCount += 1;
        bestDifficulty := Nat.max(bestDifficulty, miner.bestDifficulty);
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
    switch (miners.get({ btcAddress; name })) {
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
    switch (miners.get({ btcAddress; name })) {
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
