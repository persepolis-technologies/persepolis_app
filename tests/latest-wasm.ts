import { existsSync } from 'node:fs';
import { resolve } from 'node:path';

export const PROJECT_ROOT = resolve(__dirname, '..');

export const CANISTER_NAME = 'persepolis_app';

/**
 * Wasm from the latest `icp build`.
 * The motoko recipe copies it to `.icp/cache/artifacts/<canister>`.
 */
export function latestCanisterWasm(canisterName: string = CANISTER_NAME): string {
  const wasmPath = resolve(PROJECT_ROOT, '.icp', 'cache', 'artifacts', canisterName);
  if (!existsSync(wasmPath)) {
    throw new Error(
      `No build artifact for "${canisterName}". Expected ${wasmPath} after \`icp build\`.`,
    );
  }
  return wasmPath;
}
