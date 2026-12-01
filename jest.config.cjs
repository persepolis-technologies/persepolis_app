const [major = 0, minor = 0] = process.versions.node.split('.').map(Number);
if (major < 22 || (major === 22 && minor < 12)) {
  throw new Error(
    `@dfinity/pic requires Node.js >= 22.12 (current ${process.versions.node}). This repo has .nvmrc set to 22 — run \`nvm use\`, then \`npx jest\`.`,
  );
}

/** @type {import('jest').Config} */
const config = {
  watch: false,
  testMatch: ['<rootDir>/tests/**/*.spec.ts'],
  transform: {
    '^.+\\.(t|j)sx?$': '@swc/jest',
  },
  transformIgnorePatterns: [
    'node_modules/(?!.*(@noble|@scure))',
    '\\.pnp\\.[^\\/]+$',
  ],
  testEnvironment: 'node',
  globalSetup: '<rootDir>/tests/global-setup.ts',
  globalTeardown: '<rootDir>/tests/global-teardown.ts',
  testTimeout: 30_000,
};

module.exports = config;
