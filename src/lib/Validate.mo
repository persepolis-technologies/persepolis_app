import Nat "mo:core/Nat";
import Text "mo:core/Text";
import BtcAddress "BtcAddress";
import Limits "../limits";
import Types "../types";

module {
  /// Letters, digits, and `._:-`. Worker names and session ids.
  public let identityChars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._:-";
  /// Identity characters plus space, `/`, `+`, and parentheses. User agents.
  public let userAgentChars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._:- /+()";

  public type CheckedBlock = {
    btcAddress : Text;
    name : Text;
    height : Nat;
    sessionId : ?Text;
  };

  public type CheckedReport = {
    btcAddress : Text;
    name : Text;
    hashrateHs : Nat;
    bestDifficulty : Nat;
    userAgent : ?Text;
    sessionId : ?Text;
    sessionStartedAt : ?Int;
    deviceCount : Nat;
  };

  func allowed(text : Text, alphabet : Text) : Bool {
    for (c in text.chars()) {
      if (not alphabet.contains(#char c)) return false;
    };
    true;
  };

  func cleanOptional(
    value : ?Text,
    max : Nat,
    alphabet : Text,
    tooLong : Types.ReportProblem,
    invalid : Types.ReportProblem,
  ) : { #ok : ?Text; #err : Types.ReportProblem } {
    switch (value) {
      case null { #ok(null) };
      case (?text) {
        if (text.size() == 0) {
          #ok(null);
        } else if (text.size() > max) {
          #err(tooLong);
        } else if (not allowed(text, alphabet)) {
          #err(invalid);
        } else {
          #ok(?text);
        };
      };
    };
  };

  /// Field checks for one report. `now` is canister time in nanoseconds.
  /// The address in `#ok` is the canonical map key.
  public func checkReport(report : Types.Report, now : Int) : {
    #ok : CheckedReport;
    #err : Types.ReportProblem;
  } {
    if (report.name.size() == 0) return #err(#emptyName);
    if (report.name.size() > Limits.maxNameChars) return #err(#nameTooLong);
    if (not allowed(report.name, identityChars)) return #err(#invalidName);

    if (report.btcAddress.size() == 0) return #err(#emptyAddress);
    if (report.btcAddress.size() > Limits.maxAddressChars) return #err(#addressTooLong);
    let btcAddress = switch (BtcAddress.canonical(report.btcAddress)) {
      case null return #err(#invalidAddress);
      case (?address) address;
    };

    if (report.hashrateHs > Limits.maxHashrateHs) return #err(#hashrateTooHigh);
    if (report.bestDifficulty > Limits.maxBestDifficulty) return #err(#difficultyTooHigh);

    let userAgent = switch (
      cleanOptional(
        report.userAgent,
        Limits.maxUserAgentChars,
        userAgentChars,
        #userAgentTooLong,
        #invalidUserAgent,
      )
    ) {
      case (#err(problem)) return #err(problem);
      case (#ok(value)) value;
    };
    let sessionId = switch (
      cleanOptional(
        report.sessionId,
        Limits.maxSessionChars,
        identityChars,
        #sessionTooLong,
        #invalidSession,
      )
    ) {
      case (#err(problem)) return #err(problem);
      case (#ok(value)) value;
    };

    let deviceCount = switch (report.deviceCount) {
      case (null or (?0)) 1;
      case (?count) Nat.min(count, Limits.maxDeviceCount);
    };

    let sessionStartedAt = switch (report.sessionStartedAt) {
      case null { null };
      case (?started) {
        if (started < 0) return #err(#negativeSession);
        if (started < Limits.minSessionStartedAt) return #err(#sessionTooOld);
        if (started > now + Limits.maxSessionSkewNs) return #err(#sessionInFuture);
        ?started;
      };
    };

    #ok({
      btcAddress;
      name = report.name;
      hashrateHs = report.hashrateHs;
      bestDifficulty = report.bestDifficulty;
      userAgent;
      sessionId;
      sessionStartedAt;
      deviceCount;
    });
  };

  /// Field checks for one found block. The address in `#ok` is the canonical map key.
  public func checkBlock(block : Types.BlockReport) : {
    #ok : CheckedBlock;
    #err : Types.BlockProblem;
  } {
    if (block.name.size() == 0) return #err(#emptyName);
    if (block.name.size() > Limits.maxNameChars) return #err(#nameTooLong);
    if (not allowed(block.name, identityChars)) return #err(#invalidName);

    if (block.btcAddress.size() == 0) return #err(#emptyAddress);
    if (block.btcAddress.size() > Limits.maxAddressChars) return #err(#addressTooLong);
    let btcAddress = switch (BtcAddress.canonical(block.btcAddress)) {
      case null return #err(#invalidAddress);
      case (?address) address;
    };

    if (block.height < Limits.minBlockHeight) return #err(#heightTooLow);
    if (block.height > Limits.maxBlockHeight) return #err(#heightTooHigh);

    let sessionId = switch (block.sessionId) {
      case null { null };
      case (?text) {
        if (text.size() == 0) {
          null;
        } else if (text.size() > Limits.maxSessionChars) {
          return #err(#sessionTooLong);
        } else if (not allowed(text, identityChars)) {
          return #err(#invalidSession);
        } else {
          ?text;
        };
      };
    };

    #ok({
      btcAddress;
      name = block.name;
      height = block.height;
      sessionId;
    });
  };
};
