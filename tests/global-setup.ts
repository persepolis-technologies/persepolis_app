import { execFileSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { delimiter, resolve } from 'node:path';
import { PocketIcServer } from '@dfinity/pic';
import { CANISTER_NAME, PROJECT_ROOT } from './latest-wasm';

/** `icp build` shells out to `mops` and `ic-wasm`, which `npm ci` installs locally. */
function commandEnv(): NodeJS.ProcessEnv {
  const binDir = resolve(PROJECT_ROOT, 'node_modules', '.bin');
  return {
    ...process.env,
    PATH: `${binDir}${delimiter}${process.env.PATH ?? ''}`,
  };
}

function localBin(name: string): string {
  const path = resolve(PROJECT_ROOT, 'node_modules', '.bin', name);
  return existsSync(path) ? path : name;
}

export default async function globalSetup(): Promise<void> {
  const env = commandEnv();
  execFileSync(localBin('icp'), ['build'], {
    cwd: PROJECT_ROOT,
    stdio: 'inherit',
    env,
  });

  execFileSync(
    resolve(PROJECT_ROOT, 'node_modules', '.bin', 'icp-bindgen'),
    [
      '--did-file',
      resolve(PROJECT_ROOT, '.mops', '.build', `${CANISTER_NAME}.did`),
      '--out-dir',
      resolve(PROJECT_ROOT, 'tests'),
      '--actor-disabled',
      '--force',
    ],
    {
      cwd: PROJECT_ROOT,
      stdio: 'inherit',
      env,
    },
  );

  const pic = await PocketIcServer.start();
  process.env.PIC_URL = pic.getUrl();
  global.__PIC__ = pic;
}
