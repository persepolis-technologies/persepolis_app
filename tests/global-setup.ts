import { execFileSync } from 'node:child_process';
import { resolve } from 'node:path';
import { PocketIcServer } from '@dfinity/pic';
import { CANISTER_NAME, PROJECT_ROOT } from './latest-wasm';

export default async function globalSetup(): Promise<void> {
  execFileSync('icp', ['build'], {
    cwd: PROJECT_ROOT,
    stdio: 'inherit',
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
    },
  );

  const pic = await PocketIcServer.start();
  process.env.PIC_URL = pic.getUrl();
  global.__PIC__ = pic;
}
