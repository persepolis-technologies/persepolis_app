module {
  /// Samples and workers older than this are deleted.
  public let retentionNs = 2_592_000_000_000_000; // 30 days
  /// One sample a minute across that window.
  public let maxSamples = 43_200;
  /// Reports accepted in one update. An Umbrel pushes each worker once a minute.
  public let maxReports = 100;
  /// Sessions one address and name may report. A home pool stays well under this.
  public let maxDeviceCount = 100;
  /// Found blocks accepted in one update. A home pool finds these rarely.
  public let maxBlocks = 100;
  /// Height 0 is not a block a pool can find.
  public let minBlockHeight = 1;
  /// Past year 2160 at ten minutes a block. A larger height is not a real find.
  public let maxBlockHeight = 10_000_000;
  /// A miner is live when a sample arrived within this window.
  public let activeWindowNs = 180_000_000_000;
  /// Chart bucket. One point is kept per minute, `floor(time / minuteNs)`.
  /// A later push in that minute replaces the point. The next minute appends one.
  public let minuteNs = 60_000_000_000;
  /// 10 EH/s. Above this the figure is not a home miner.
  public let maxHashrateHs = 10_000_000_000_000_000_000;
  /// 2^128 - 1. A larger nat still encodes, then agent-js cannot decode
  /// getMiners (LEB128 is capped at 8192 bytes; 2^100000 is about 14 KB).
  /// Stays `Nat`. `Nat64` would narrow stable state and the candid type, and
  /// a share can pass 2^64.
  public let maxBestDifficulty : Nat = 0xFFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF;
  /// Bitcoin genesis block, 2009-01-03T18:15:05Z, in nanoseconds.
  public let minSessionStartedAt : Int = 1_231_006_505_000_000_000;
  /// A pool clock may sit a little ahead of canister time. One day.
  public let maxSessionSkewNs : Int = 86_400_000_000_000;
  public let maxNameChars = 64;
  public let maxAddressChars = 128;
  public let maxUserAgentChars = 128;
  public let maxSessionChars = 32;
  /// Why a miner or the canister was paused, resumed, or removed.
  public let maxReasonChars = 256;
  /// Oldest audit entries are dropped after this.
  public let maxAuditEntries = 100;
  /// id.ai principals one Umbrel may pair for remote reboot.
  public let maxControllers = 8;
  /// A reboot intent expires if the Umbrel has not finished it.
  public let intentTtlNs = 900_000_000_000; // 15 minutes
  /// Ack reason from the Umbrel after a reboot attempt.
  public let maxIntentReasonChars = 256;
};
