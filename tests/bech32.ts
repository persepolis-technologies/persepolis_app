const CHARSET = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
const GENERATOR = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3];

function polymod(values: number[]): number {
  let chk = 1;
  for (const value of values) {
    const top = chk >>> 25;
    chk = (((chk & 0x1ffffff) << 5) ^ value) >>> 0;
    for (let i = 0; i < GENERATOR.length; i++) {
      if ((top >>> i) & 1) {
        chk = (chk ^ GENERATOR[i]!) >>> 0;
      }
    }
  }
  return chk;
}

function hrpExpand(hrp: string): number[] {
  const high: number[] = [];
  const low: number[] = [];
  for (const char of hrp) {
    const code = char.charCodeAt(0);
    high.push(code >> 5);
    low.push(code & 31);
  }
  return [...high, 0, ...low];
}

function convertBits(data: Uint8Array, from: number, to: number): number[] {
  let acc = 0;
  let bits = 0;
  const maxv = (1 << to) - 1;
  const out: number[] = [];
  for (const value of data) {
    acc = (acc << from) | value;
    bits += from;
    while (bits >= to) {
      bits -= to;
      out.push((acc >> bits) & maxv);
    }
  }
  if (bits > 0) {
    out.push((acc << (to - bits)) & maxv);
  }
  return out;
}

/** BIP173 P2WPKH (`bc1q` + a 20-byte witness program). */
export function p2wpkh(program: Uint8Array): string {
  if (program.length !== 20) {
    throw new Error('P2WPKH program must be 20 bytes');
  }
  const data = [0, ...convertBits(program, 8, 5)];
  const mod = (polymod([...hrpExpand('bc'), ...data, 0, 0, 0, 0, 0, 0]) ^ 1) >>> 0;
  let chars = 'bc1';
  for (const value of data) {
    chars += CHARSET[value];
  }
  for (let i = 0; i < 6; i++) {
    chars += CHARSET[(mod >>> (5 * (5 - i))) & 31];
  }
  return chars;
}

/** Distinct mainnet addresses. Index 0 is not the BIP173 vector. */
export function workerAddress(index: number): string {
  const program = new Uint8Array(20);
  program[0] = 0x20;
  program[1] = (index >>> 24) & 0xff;
  program[2] = (index >>> 16) & 0xff;
  program[3] = (index >>> 8) & 0xff;
  program[4] = index & 0xff;
  return p2wpkh(program);
}

const bip173 = p2wpkh(
  Uint8Array.from([
    0x75, 0x1e, 0x76, 0xe8, 0x19, 0x91, 0x96, 0xd4, 0x54, 0x94, 0x1c, 0x45, 0xd1,
    0xb3, 0xa3, 0x23, 0xf1, 0x43, 0x3b, 0xd6,
  ]),
);
if (bip173 !== 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4') {
  throw new Error(`bech32 encoder drift: ${bip173}`);
}
