import type { E2EConfig } from 'e2e';
import { mobile } from '@e2e-dev/mobile';

/**
 * The mobile engine on redroid: Android 15 in a Docker container, which adb
 * reaches over TCP. `pnpm redroid:start` starts one and connects adb to it,
 * so agent-device lists it as a connected Android device under its serial,
 * `localhost:5555`. `REDROID_SERIAL` names another one. The suite drives the
 * AOSP Settings app every redroid image ships, so it needs no app build.
 */
const serial = process.env.REDROID_SERIAL ?? 'localhost:5555';

export default {
  projectId: 'dev.e2e.redroid-smoke',
  tests: 'tests/**/*.e2e.ts',
  targets: [
    {
      name: 'redroid',
      engine: mobile({ platform: 'android', device: serial, session: 'e2e-redroid-smoke' }),
      app: { bundleId: 'com.android.settings' },
    },
  ],
  workers: 1,
  reporters: ['list'],
} satisfies E2EConfig;
