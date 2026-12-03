import Runtime "mo:core/Runtime";
import Text "mo:core/Text";
import { suite; test } "mo:test";
import BtcAddress "../src/lib/BtcAddress";
import Sha256 "../src/lib/Sha256";
import Validate "../src/lib/Validate";
import Limits "../src/limits";
import Types "../src/types";

let p2wpkh = "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4";
let p2wsh = "bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3";
let p2tr = "bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0";
let p2pkh = "1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa";
let p2sh = "33FFrcn4Tv1qgGEuXPkkPdr44DuWp3RzPo";
let now = Limits.minSessionStartedAt + Limits.maxSessionSkewNs * 10;

func fail(message : Text) : None {
  Runtime.trap(message);
};

func pow2(exp : Nat) : Nat {
  var value = 1;
  var i = 0;
  while (i < exp) {
    value *= 2;
    i += 1;
  };
  value;
};

func base() : Types.Report = {
  btcAddress = p2wpkh;
  name = "s21";
  hashrateHs = 1;
  bestDifficulty = 1;
  userAgent = null;
  sessionId = null;
  sessionStartedAt = null;
};

func expectProblem(report : Types.Report, problem : Types.ReportProblem) {
  switch (Validate.checkReport(report, now)) {
    case (#err(got)) {
      if (got != problem) fail("unexpected problem");
    };
    case (#ok(_)) fail("expected a problem");
  };
};

func expectOk(report : Types.Report) : Validate.CheckedReport {
  switch (Validate.checkReport(report, now)) {
    case (#ok(checked)) checked;
    case (#err(_)) fail("expected a valid report");
  };
};

suite(
  "sha256",
  func() {
    test(
      "hashes the empty string and abc",
      func() {
        let empty = Sha256.hash([]);
        if (empty.size() != 32 or empty[0] != 0xe3 or empty[1] != 0xb0 or empty[31] != 0x55) {
          fail("empty sha256");
        };
        let abc = Sha256.hash([0x61, 0x62, 0x63]);
        if (abc[0] != 0xba or abc[1] != 0x78 or abc[2] != 0x16 or abc[31] != 0xad) {
          fail("abc sha256");
        };
      },
    );
  },
);

suite(
  "bitcoin address",
  func() {
    test(
      "accepts mainnet bech32, bech32m, and base58",
      func() {
        if (BtcAddress.canonical(p2wpkh) != ?p2wpkh) fail("p2wpkh");
        if (BtcAddress.canonical(p2wsh) != ?p2wsh) fail("p2wsh");
        if (BtcAddress.canonical(p2tr) != ?p2tr) fail("p2tr");
        if (BtcAddress.canonical(p2pkh) != ?p2pkh) fail("p2pkh");
        if (BtcAddress.canonical(p2sh) != ?p2sh) fail("p2sh");
      },
    );

    test(
      "folds bech32 case and rejects mixed case, testnet, and bad checksums",
      func() {
        if (BtcAddress.canonical(p2wpkh.toUpper()) != ?p2wpkh) fail("upper");
        if (BtcAddress.canonical(p2tr.toUpper()) != ?p2tr) fail("upper taproot");
        if (BtcAddress.canonical("Bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4") != null) {
          fail("mixed");
        };
        if (BtcAddress.canonical("tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx") != null) {
          fail("testnet");
        };
        if (BtcAddress.canonical("bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t5") != null) {
          fail("bad bech32 checksum");
        };
        if (BtcAddress.canonical(p2pkh.toLower()) != null) fail("base58 case");
        if (BtcAddress.canonical("1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNb") != null) {
          fail("bad base58 checksum");
        };
        if (BtcAddress.canonical("") != null) fail("empty");
        if (BtcAddress.lookup("not-an-address") != "not-an-address") fail("lookup raw");
      },
    );
  },
);

suite(
  "report fields",
  func() {
    test(
      "caps best difficulty at 2^128 - 1",
      func() {
        let atCap = expectOk({ base() with bestDifficulty = Limits.maxBestDifficulty });
        if (atCap.bestDifficulty != Limits.maxBestDifficulty) fail("cap stored");
        expectProblem(
          { base() with bestDifficulty = Limits.maxBestDifficulty + 1 },
          #difficultyTooHigh,
        );
        expectProblem(
          { base() with bestDifficulty = pow2(100000) },
          #difficultyTooHigh,
        );
      },
    );

    test(
      "checks session time against genesis and a one day skew",
      func() {
        ignore expectOk({ base() with sessionStartedAt = ?Limits.minSessionStartedAt });
        ignore expectOk({
          base() with sessionStartedAt = ?(now + Limits.maxSessionSkewNs);
        });
        expectProblem({ base() with sessionStartedAt = ?-1 }, #negativeSession);
        expectProblem(
          { base() with sessionStartedAt = ?(Limits.minSessionStartedAt - 1) },
          #sessionTooOld,
        );
        expectProblem(
          { base() with sessionStartedAt = ?(now + Limits.maxSessionSkewNs + 1) },
          #sessionInFuture,
        );
      },
    );

    test(
      "restricts text and normalises the address key",
      func() {
        let checked = expectOk({
          base() with
          btcAddress = p2wpkh.toUpper();
          userAgent = ?"cgminer/4.11.1 (Antminer S21)";
          sessionId = ?"sess-0001";
        });
        if (checked.btcAddress != p2wpkh) fail("canonical key");
        expectProblem({ base() with name = "\u{0}\n<script>" }, #invalidName);
        expectProblem({ base() with name = "has space" }, #invalidName);
        expectProblem({ base() with userAgent = ?"\n<script>" }, #invalidUserAgent);
        expectProblem({ base() with sessionId = ?"ab\n" }, #invalidSession);
        ignore expectOk({ base() with userAgent = ?""; sessionId = null });
      },
    );
  },
);
