import assert from 'node:assert/strict';
import {describe, it, before, after} from 'node:test';

import {remote} from 'webdriverio';
import type {Browser} from 'webdriverio';

import {HOST, PORT, TEST_TIMEOUT, TEXT_EDIT_BUNDLE_ID} from '../utils.js';

const CAPS = {
  platformName: 'mac',
  'appium:automationName': 'mac2',
  'appium:bundleId': TEXT_EDIT_BUNDLE_ID,
};

describe('Mac2Driver - windows', {timeout: TEST_TIMEOUT}, () => {
  let driver: Browser;

  before(async () => {
    driver = await remote({hostname: HOST, port: PORT, capabilities: CAPS});
  });

  after(async () => {
    await driver?.deleteSession();
  });

  it('should list displays with rects and scales', async () => {
    const displays = (await driver.executeScript('macos: listDisplays', [])) as Record<string, any>;
    const main = Object.values(displays).find((d) => d.isMain);
    assert.ok(main.rect.width > 0 && main.rect.height > 0);
    assert.ok(main.scale >= 1);
  });

  it('should list windows', async () => {
    const windows = (await driver.executeScript('macos: listWindows', [])) as any[];
    assert.ok(windows.length > 0);
    assert.ok(windows[0].rect.width > 0);
  });

  it('should return stable window handles', async () => {
    const handle = await driver.getWindowHandle();
    const handles = await driver.getWindowHandles();
    assert.equal(typeof handle, 'string');
    assert.ok(handle.length > 0);
    assert.ok(handles.includes(handle));
    assert.equal(await driver.getWindowHandle(), handle);
    assert.deepEqual(await driver.getWindowHandles(), handles);
  });

  it('should keep the same window handle while minimized and after restoration', async () => {
    const FLAG_COMMAND = 1 << 4;
    await driver.executeScript('macos: terminateApp', [{bundleId: TEXT_EDIT_BUNDLE_ID}]);
    await driver.executeScript('macos: launchApp', [
      {
        bundleId: TEXT_EDIT_BUNDLE_ID,
        arguments: ['-ApplePersistenceIgnoreState', 'YES', '-NSShowAppCentricOpenPanelInsteadOfUntitledFile', 'NO'],
      },
    ]);

    let initialWindows: any[] = [];
    try {
      await driver.waitUntil(
        async () => {
          initialWindows = (await driver.executeScript('macos: listWindows', [])) as any[];
          return initialWindows.length > 0;
        },
        {timeout: 3000, interval: 200},
      );
    } catch {
      await driver.executeScript('macos: activateApp', [{bundleId: TEXT_EDIT_BUNDLE_ID}]);
      await driver.executeScript('macos: keys', [{keys: [{key: 'n', modifierFlags: FLAG_COMMAND}]}]);
      await driver.waitUntil(
        async () => {
          initialWindows = (await driver.executeScript('macos: listWindows', [])) as any[];
          return initialWindows.length > 0;
        },
        {timeout: 10000, interval: 200, timeoutMsg: 'Expected TextEdit fixture to open a document window'},
      );
    }
    assert.equal(initialWindows.length, 1, 'Expected fixture with exactly one minimizable window');
    const [originalWindow] = initialWindows;
    assert.equal(originalWindow.isMinimized, false);

    const handle = await driver.getWindowHandle();
    assert.deepEqual(await driver.getWindowHandles(), [handle]);

    let attemptedMinimize = false;
    let bodyError: unknown;
    let cleanupError: unknown;
    let restored: Record<string, any> | undefined;
    try {
      attemptedMinimize = true;
      const minimizedWindow = (await driver.executeScript('macos: adjustWindow', [
        {windowId: originalWindow.windowId, state: 'minimized'},
      ])) as any;
      assert.equal(minimizedWindow.isMinimized, true);
      assert.deepEqual(await driver.executeScript('macos: listWindows', []), []);
      assert.equal(await driver.getWindowHandle(), handle);
      assert.deepEqual(await driver.getWindowHandles(), [handle]);
    } catch (err) {
      bodyError = err;
      throw err;
    } finally {
      if (attemptedMinimize) {
        try {
          restored = (await driver.executeScript('macos: adjustWindow', [{state: 'normal'}])) as any;
        } catch (err) {
          if (!bodyError) {
            cleanupError = err;
          }
        }
      }
    }
    if (cleanupError) {
      throw cleanupError;
    }

    assert.equal(restored?.isMinimized, false);
    const visibleAfterCleanup = (await driver.executeScript('macos: listWindows', [])) as any[];
    assert.equal(visibleAfterCleanup.length, 1);
    assert.equal(visibleAfterCleanup[0].isMinimized, false);
    assert.equal(visibleAfterCleanup[0].title, originalWindow.title);
    assert.equal(await driver.getWindowHandle(), handle);
    assert.deepEqual(await driver.getWindowHandles(), [handle]);
  });

  it('should resize and move a window', async () => {
    const win = (await driver.executeScript('macos: adjustWindow', [{x: 120, y: 140, width: 640, height: 480}])) as any;
    assert.deepEqual(win.rect, {x: 120, y: 140, width: 640, height: 480});
  });

  it('should minimize and restore a window', async () => {
    const minimized = (await driver.executeScript('macos: adjustWindow', [{state: 'minimized'}])) as any;
    assert.equal(minimized.isMinimized, true);
    const restored = (await driver.executeScript('macos: adjustWindow', [{state: 'normal'}])) as any;
    assert.equal(restored.isMinimized, false);
  });

  it('should maximize a window on a display', async () => {
    const displays = Object.values((await driver.executeScript('macos: listDisplays', [])) as Record<string, any>);
    const win = (await driver.executeScript('macos: adjustWindow', [
      {state: 'maximized', displayId: displays[0].id},
    ])) as any;
    assert.equal(win.displayId, displays[0].id);
    assert.ok(win.rect.width <= displays[0].rect.width && win.rect.height <= displays[0].rect.height);
  });

  it('should reject state combined with geometry', async () => {
    await assert.rejects(
      driver.executeScript('macos: adjustWindow', [{state: 'minimized', x: 10}]),
      /cannot be combined/,
    );
  });

  it('should move a window to a display', async () => {
    const displays = Object.values((await driver.executeScript('macos: listDisplays', [])) as Record<string, any>);
    const win = (await driver.executeScript('macos: adjustWindow', [{displayId: displays[0].id, x: 50, y: 60}])) as any;
    assert.equal(win.displayId, displays[0].id);
    assert.equal(win.rect.x, displays[0].rect.x + 50);
  });

  it('should reject malformed identifiers', async () => {
    await assert.rejects(
      driver.executeScript('macos: adjustWindow', [{windowId: 123, width: 640}]),
      /'windowId' must be a string/,
    );
    await assert.rejects(
      driver.executeScript('macos: adjustWindow', [{displayId: {}, x: 0}]),
      /'displayId' must be a number/,
    );
  });

  it('should reject an unknown display', async () => {
    await assert.rejects(
      driver.executeScript('macos: adjustWindow', [{displayId: 999999, x: 0}]),
      /display .* is unknown/,
    );
  });
});
