/**
 * What the mobile engine does on redroid, against AOSP Settings: reading the
 * screen, taps, back, swipes, typing, screenshots, recordings, and the
 * device controls. The two controls redroid lacks fail with
 * UNSUPPORTED_CAPABILITY, and the suite pins that, so a redroid image or
 * driver that gains them shows up here.
 */

import { statSync } from 'node:fs';
import { test } from '@e2e-dev/mobile';
import { expect } from 'e2e';

/** What a rejected promise carried, for asserting on its error code. */
async function rejection(promise: Promise<unknown>): Promise<{ code?: string } | undefined> {
  return promise.then(
    () => undefined,
    (error: unknown) => error as { code?: string },
  );
}

// Settings search opens on top of Settings' own task, so a plain launch can
// land on a screen an earlier test left. Each test starts Settings afresh.
test.beforeEach(async ({ context, screen }) => {
  await context.openApp('com.android.settings', { relaunch: true });
  await expect(screen.getByText('Network & internet')).toBeVisible();
});

test.describe('redroid: driving the app', () => {
  test('reads the Settings list', async ({ screen }) => {
    await expect(screen.getByText('Battery')).toBeVisible();
    await expect(screen.getByText('Connected devices')).toBeVisible();
  });

  test('taps into a screen and goes back', async ({ context, screen }) => {
    await screen.getByText('Apps').tap();
    await expect(screen.getByText('Network & internet')).toBeHidden();
    await context.back();
    await expect(screen.getByText('Network & internet')).toBeVisible();
  });

  test('scrolls the list to its end and back', async ({ screen }) => {
    await screen.scrollTo('bottom');
    await expect(screen.getByText('System')).toBeVisible();
    await expect(screen.getByText('Network & internet')).toBeHidden();
    await screen.scrollTo('top');
    await expect(screen.getByText('Network & internet')).toBeVisible();
  });

  test('types into the Settings search field', async ({ context, screen }) => {
    await screen.getByText('Search settings').tap();
    const field = screen.getByTestId('android:id/search_src_text');
    await field.fill('battery');
    await expect(field).toHaveValue('battery');
    await context.back();
    await context.back();
  });

  test('takes a screenshot', async ({ app }) => {
    const file = await app.screenshot('settings');
    expect(statSync(file).size).toBeGreaterThan(1000);
  });

  test('records a span of video', { video: 'off' }, async ({ app, context, screen }) => {
    await app.startRecording({ name: 'apps' });
    await screen.getByText('Apps').tap();
    await expect(screen.getByText('Network & internet')).toBeHidden();
    const [video] = await app.stopRecording();
    // A local device records to a file; a hosted one would return a link.
    expect(video !== undefined && 'path' in video && statSync(video.path).size > 1000).toBe(true);
    await context.back();
  });
});

test.describe('redroid: device controls', () => {
  test('rotates the screen', async ({ context }) => {
    await context.setOrientation('landscape-left');
    await context.setOrientation('portrait');
  });

  test('switches dark and light appearance', async ({ context }) => {
    await context.setAppearance('dark');
    await context.setAppearance('light');
  });

  test('presses hardware buttons and goes home', async ({ context }) => {
    await context.pressButton('volume-up');
    await context.home();
    expect((await context.foregroundApp()).bundleId).not.toBe('com.android.settings');
  });

  test('toggles airplane mode', async ({ context }) => {
    await context.setAirplaneMode(true);
    await context.setAirplaneMode(false);
  });

  // redroid's images have no shell command for the clipboard service.
  test('has no clipboard', async ({ context }) => {
    expect(await rejection(context.setClipboard('hello redroid'))).toMatchObject({ code: 'UNSUPPORTED_CAPABILITY' });
  });

  // Coordinates go through the Android emulator's console, which redroid has none of.
  test('has no simulated location', async ({ context }) => {
    expect(await rejection(context.setLocation({ latitude: 52.23, longitude: 21.01 }))).toMatchObject({ code: 'UNSUPPORTED_CAPABILITY' });
  });
});
