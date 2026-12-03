import Array "mo:core/Array";
import Nat "mo:core/Nat";
import Nat8 "mo:core/Nat8";
import Nat32 "mo:core/Nat32";
import VarArray "mo:core/VarArray";

/// SHA-256. Used to check a base58 Bitcoin address checksum.
module {
  let K : [Nat32] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  func rotr(x : Nat32, n : Nat32) : Nat32 {
    (x >> n) | (x << ((32 : Nat32) - n));
  };

  func ch(x : Nat32, y : Nat32, z : Nat32) : Nat32 {
    (x & y) ^ ((x ^ (0xffffffff : Nat32)) & z);
  };

  func maj(x : Nat32, y : Nat32, z : Nat32) : Nat32 {
    (x & y) ^ (x & z) ^ (y & z);
  };

  func byte(n : Nat) : Nat8 {
    (n % 256).toNat8();
  };

  func wordAt(data : [var Nat8], offset : Nat) : Nat32 {
    (data[offset].toNat32() << 24)
    | (data[offset + 1].toNat32() << 16)
    | (data[offset + 2].toNat32() << 8)
    | data[offset + 3].toNat32();
  };

  func putWord(out : [var Nat8], offset : Nat, word : Nat32) {
    out[offset] := byte((word >> 24).toNat());
    out[offset + 1] := byte(((word >> 16) & 0xff).toNat());
    out[offset + 2] := byte(((word >> 8) & 0xff).toNat());
    out[offset + 3] := byte((word & 0xff).toNat());
  };

  /// Hash `message`. The result is 32 bytes.
  public func hash(message : [Nat8]) : [Nat8] {
    let msgLen = message.size();
    var paddedLen = msgLen + 9;
    let rem = paddedLen % 64;
    if (rem != 0) {
      paddedLen += 64 - rem;
    };

    let data = Array.repeat<Nat8>(0, paddedLen).toVarArray();
    var i = 0;
    while (i < msgLen) {
      data[i] := message[i];
      i += 1;
    };
    data[msgLen] := 0x80;

    var bitLen = msgLen * 8;
    var end = paddedLen;
    var lengthBytes = 8;
    while (lengthBytes > 0) {
      end -= 1;
      lengthBytes -= 1;
      data[end] := byte(bitLen);
      bitLen /= 256;
    };

    var h0 : Nat32 = 0x6a09e667;
    var h1 : Nat32 = 0xbb67ae85;
    var h2 : Nat32 = 0x3c6ef372;
    var h3 : Nat32 = 0xa54ff53a;
    var h4 : Nat32 = 0x510e527f;
    var h5 : Nat32 = 0x9b05688c;
    var h6 : Nat32 = 0x1f83d9ab;
    var h7 : Nat32 = 0x5be0cd19;

    var offset = 0;
    while (offset < paddedLen) {
      let w = Array.repeat<Nat32>(0, 64).toVarArray();
      i := 0;
      while (i < 16) {
        w[i] := wordAt(data, offset + i * 4);
        i += 1;
      };
      while (i < 64) {
        let w15 = w[i - 15];
        let w2 = w[i - 2];
        let s0 = rotr(w15, 7) ^ rotr(w15, 18) ^ (w15 >> 3);
        let s1 = rotr(w2, 17) ^ rotr(w2, 19) ^ (w2 >> 10);
        w[i] := w[i - 16] +% s0 +% w[i - 7] +% s1;
        i += 1;
      };

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      i := 0;
      while (i < 64) {
        let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        let temp1 = h +% s1 +% ch(e, f, g) +% K[i] +% w[i];
        let temp2 = s0 +% maj(a, b, c);
        h := g;
        g := f;
        f := e;
        e := d +% temp1;
        d := c;
        c := b;
        b := a;
        a := temp1 +% temp2;
        i += 1;
      };

      h0 := h0 +% a;
      h1 := h1 +% b;
      h2 := h2 +% c;
      h3 := h3 +% d;
      h4 := h4 +% e;
      h5 := h5 +% f;
      h6 := h6 +% g;
      h7 := h7 +% h;
      offset += 64;
    };

    let out = Array.repeat<Nat8>(0, 32).toVarArray();
    putWord(out, 0, h0);
    putWord(out, 4, h1);
    putWord(out, 8, h2);
    putWord(out, 12, h3);
    putWord(out, 16, h4);
    putWord(out, 20, h5);
    putWord(out, 24, h6);
    putWord(out, 28, h7);
    out.toArray();
  };
};
