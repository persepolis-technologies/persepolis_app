import type { PocketIcServer } from '@dfinity/pic';

declare global {
  var __PIC__: PocketIcServer | undefined;

  namespace NodeJS {
    interface ProcessEnv {
      PIC_URL: string;
    }
  }
}

export {};
