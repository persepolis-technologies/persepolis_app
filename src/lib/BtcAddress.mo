import Array "mo:core/Array";
import Char "mo:core/Char";
import List "mo:core/List";
import Nat "mo:core/Nat";
import Nat32 "mo:core/Nat32";
import Text "mo:core/Text";
import Sha256 "Sha256";

/// Mainnet Bitcoin addresses.
/// Bech32 and bech32m (BIP173 / BIP350) are stored in lowercase.
/// Base58 P2PKH and P2SH keep the case the checksum was computed with.
module {
  let bech32Charset = "qpzry9x8gf2tvdw0s3jn54khce6mua7l";
  let base58Alphabet = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";
  let generator : [Nat32] = [
    0x3b6a57b2,
    0x26508e6d,
    0x1ea119fa,
    0x3d4233dd,
    0x2a1462b3,
  ];
  let bech32Const : Nat32 = 1;
  let bech32mConst : Nat32 = 0x2bc830a3;

  func hasMixedCase(text : Text) : Bool {
    var lower = false;
    var upper = false;
    for (c in text.chars()) {
      if (c.isLower()) lower := true;
      if (c.isUpper()) upper := true;
    };
    lower and upper;
  };

  func bech32Value(c : Char) : ?Nat32 {
    var index : Nat32 = 0;
    for (candidate in bech32Charset.chars()) {
      if (candidate == c) return ?index;
      index += 1;
    };
    null;
  };

  func polymod(values : [Nat32]) : Nat32 {
    var chk : Nat32 = 1;
    for (value in values.values()) {
      let top = chk >> 25;
      chk := ((chk & 0x1ffffff) << 5) ^ value;
      for (i in generator.keys()) {
        if ((top >> i.toNat32()) & 1 == 1) {
          chk ^= generator[i];
        };
      };
    };
    chk;
  };

  func hrpExpand(hrp : Text) : [Nat32] {
    let values = List.empty<Nat32>();
    for (c in hrp.chars()) {
      values.add(c.toNat32() >> 5);
    };
    values.add(0 : Nat32);
    for (c in hrp.chars()) {
      values.add(c.toNat32() & 31);
    };
    values.toArray();
  };

  /// 5-bit groups to bytes. Rejects non-zero leftover padding.
  func convertBits(data : [Nat32]) : ?[Nat8] {
    let maxv : Nat32 = 0xff;
    let maxAcc : Nat32 = 0xfff;
    var acc : Nat32 = 0;
    var bits : Nat = 0;
    let out = List.empty<Nat8>();
    for (value in data.values()) {
      if (value > 31) return null;
      acc := ((acc << 5) | value) & maxAcc;
      bits += 5;
      while (bits >= 8) {
        bits -= 8;
        let extracted = (acc >> bits.toNat32()) & maxv;
        out.add(extracted.toNat8());
      };
    };
    let padShift : Nat = if (bits < 8) { 8 - bits } else { 0 };
    if (bits >= 5 or ((acc << padShift.toNat32()) & maxv) != 0) {
      return null;
    };
    ?out.toArray();
  };

  func decodeBech32(lowered : Text) : ?Text {
    if (lowered.size() < 14 or lowered.size() > 90) return null;
    let dataText = switch (lowered.stripStart(#text "bc1")) {
      case null return null;
      case (?rest) rest;
    };
    if (dataText.size() < 7) return null;

    let data = List.empty<Nat32>();
    for (c in dataText.chars()) {
      switch (bech32Value(c)) {
        case null return null;
        case (?value) data.add(value);
      };
    };
    let values = data.toArray();
    let version = values[0];
    if (version > 16) return null;

    let expanded = List.empty<Nat32>();
    for (part in hrpExpand("bc").values()) {
      expanded.add(part);
    };
    for (part in values.values()) {
      expanded.add(part);
    };
    let checksum = polymod(expanded.toArray());
    let expected = if (version == 0) { bech32Const } else { bech32mConst };
    if (checksum != expected) return null;

    if (values.size() < 7) return null;
    // Groups after the witness version and before the 6-character checksum.
    let checksumGroups = 6;
    var groupCount = 0;
    var left = values.size();
    while (left > checksumGroups + 1) {
      left -= 1;
      groupCount += 1;
    };
    let programGroups = Array.tabulate(
      groupCount,
      func i = values[i + 1],
    );
    let program = switch (convertBits(programGroups)) {
      case null return null;
      case (?bytes) bytes;
    };
    let length = program.size();
    let lengthOk = if (version == 0) {
      length == 20 or length == 32;
    } else {
      length >= 2 and length <= 40;
    };
    if (not lengthOk) return null;
    ?lowered;
  };

  func base58Value(c : Char) : ?Nat {
    var index = 0;
    for (candidate in base58Alphabet.chars()) {
      if (candidate == c) return ?index;
      index += 1;
    };
    null;
  };

  func decodeBase58(text : Text) : ?Text {
    if (text.size() < 26 or text.size() > 35) return null;

    var zeros = 0;
    for (c in text.chars()) {
      if (c == '1') zeros += 1 else break;
    };

    var num : Nat = 0;
    var seen = 0;
    for (c in text.chars()) {
      if (seen >= zeros) {
        switch (base58Value(c)) {
          case null return null;
          case (?digit) num := num * 58 + digit;
        };
      };
      seen += 1;
    };

    let tail = List.empty<Nat8>();
    while (num > 0) {
      tail.add((num % 256).toNat8());
      num /= 256;
    };
    let little = tail.toArray();
    let payloadLen = zeros + little.size();
    if (payloadLen != 25) return null;

    let payload = Array.tabulate<Nat8>(
      payloadLen,
      func i = if (i < zeros) { 0 } else { little[little.size() - 1 - (i - zeros)] },
    );
    let version = payload[0];
    if (version != 0 and version != 5) return null;

    let body = Array.tabulate(21, func i = payload[i]);
    let digest = Sha256.hash(Sha256.hash(body));
    if (
      payload[21] != digest[0] or payload[22] != digest[1] or payload[23] != digest[2] or payload[24] != digest[3]
    ) {
      return null;
    };
    ?text;
  };

  /// Canonical mainnet address, or null when `raw` is not one.
  public func canonical(raw : Text) : ?Text {
    if (raw.size() == 0 or raw.size() > 128) return null;
    let lowered = raw.toLower();
    if (
      lowered.startsWith(#text "bc1") or lowered.startsWith(#text "tb1") or lowered.startsWith(#text "bcrt1")
    ) {
      if (hasMixedCase(raw) or not lowered.startsWith(#text "bc1")) return null;
      decodeBech32(lowered);
    } else {
      decodeBase58(raw);
    };
  };

  /// Address used as a map key. Invalid text is returned unchanged so a miner
  /// stored before format checks still answers an exact lookup.
  public func lookup(raw : Text) : Text {
    switch (canonical(raw)) {
      case (?address) address;
      case null raw;
    };
  };
};
