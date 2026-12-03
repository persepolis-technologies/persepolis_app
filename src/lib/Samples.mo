import Nat "mo:core/Nat";
import Queue "mo:core/Queue";
import Limits "../limits";
import Types "../types";

/// Chart history. One point per minute of canister time, for 30 days.
module {
  /// Minute containing `at`. Canister time is non-negative, so truncating
  /// division is floor(at / minute).
  func minuteBucket(at : Int) : Int {
    let minute = Limits.minuteNs.toInt();
    at / minute * minute;
  };

  public func withinRetention(at : Int, now : Int) : Bool {
    now - at <= Limits.retentionNs;
  };

  /// Drop points past 30 days, then the oldest, until the queue fits.
  public func trimSamples(samples : Queue.Queue<Types.HashratePoint>, now : Int) {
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

  /// Keep the latest reading in each minute. A later push in the same minute
  /// replaces that point. The next minute appends, even when it arrives
  /// less than 60 seconds after the previous push.
  public func recordSample(samples : Queue.Queue<Types.HashratePoint>, now : Int, hashrateHs : Nat) {
    switch (samples.peekBack()) {
      case (?last) {
        if (minuteBucket(last.at) == minuteBucket(now)) {
          ignore samples.popBack();
        };
      };
      case null {};
    };
    samples.pushBack({ at = now; hashrateHs });
    trimSamples(samples, now);
  };
};
