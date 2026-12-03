import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';

export const PROJECT_ROOT = resolve(__dirname, '..');

export const CANISTER_NAME = 'persepolis_app';

const SHA256_HEX = /^[0-9a-fA-F]{64}$/;

/**
 * Wasm from the latest `icp build`.
 *
 * icp-cli 1.9 stores one copy of each module at
 * `.icp/cache/artifacts/.modules/<sha256>.wasm` and writes that hash to
 * `.icp/cache/artifacts/.refs/<canister>`. Older releases wrote the module
 * itself to `.icp/cache/artifacts/<canister>`.
 */
export function latestCanisterWasm(canisterName: string = CANISTER_NAME): string {
  const artifacts = resolve(PROJECT_ROOT, '.icp', 'cache', 'artifacts');
  const fromRef = moduleFromRef(artifacts, canisterName);
  if (fromRef) return fromRef;

  const legacyPath = resolve(artifacts, canisterName);
  if (existsSync(legacyPath)) return legacyPath;

  const refPath = resolve(artifacts, '.refs', canisterName);
  throw new Error(
    `No build artifact for "${canisterName}". Expected ${refPath} to name a module under ${resolve(artifacts, '.modules')} (icp-cli 1.9) or ${legacyPath} (older icp-cli) after \`icp build\`.`,
  );
}

function moduleFromRef(artifacts: string, canisterName: string): string | undefined {
  const refPath = resolve(artifacts, '.refs', canisterName);
  if (!existsSync(refPath)) return undefined;

  const hash = readFileSync(refPath, 'utf8').trim();
  if (!SHA256_HEX.test(hash)) return undefined;

  const names = hash === hash.toLowerCase() ? [hash] : [hash, hash.toLowerCase()];
  for (const name of names) {
    const modulePath = resolve(artifacts, '.modules', `${name}.wasm`);
    if (existsSync(modulePath)) return modulePath;
  }
  return undefined;
}
