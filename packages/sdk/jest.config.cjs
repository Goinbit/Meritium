module.exports = {
  preset: 'ts-jest',
  testEnvironment: 'node',
  roots: ['<rootDir>/test'],
  testMatch: ['**/*.test.ts'],
  moduleFileExtensions: ['ts', 'js', 'json'],
  // 2026-11-04: e2e/stress suites were written against an aspirational API
  // (`MeritiumSDK`/`SDKConfig`) that the SDK never exported (real surface is
  // `MeritiumClient` + modules). They never compiled. Excluded until the
  // SDK-track milestone rewrites them against the actual client API.
  testPathIgnorePatterns: ['e2e\\.test\\.ts$', 'stress\\.test\\.ts$'],
};
