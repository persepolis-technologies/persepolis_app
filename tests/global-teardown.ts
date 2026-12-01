export default async function globalTeardown(): Promise<void> {
  await global.__PIC__?.stop();
}
