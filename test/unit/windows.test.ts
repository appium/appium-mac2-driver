import assert from 'node:assert/strict';
import {describe, it} from 'node:test';

import {errors} from 'appium/driver.js';

import {Mac2Driver} from '../../lib/driver.js';
import type {WindowInfo} from '../../lib/types.js';

function makeWindow(overrides: Partial<WindowInfo> & {windowId: string}): WindowInfo {
  return {
    title: 'Window',
    rect: {x: 0, y: 0, width: 800, height: 600},
    displayId: 1,
    isMain: false,
    isFocused: false,
    isMinimized: false,
    isFullscreen: false,
    isMovable: true,
    isResizable: true,
    ...overrides,
  };
}

function makeDriver(windows: unknown = []) {
  const driver = new Mac2Driver({} as any);
  const wdaCalls: unknown[][] = [];
  (driver as any)._wda = {
    proxy: {
      command: async (...args: unknown[]) => {
        wdaCalls.push(args);
        return windows;
      },
    },
  };
  return {driver, wdaCalls};
}

describe('window handles', () => {
  describe('getWindowHandles', () => {
    it('returns all window identifiers in order from WDA', async () => {
      const {driver, wdaCalls} = makeDriver([
        makeWindow({windowId: 'win-1', title: 'First'}),
        makeWindow({windowId: 'win-2', title: 'Second', isMain: true}),
      ]);

      assert.deepEqual(await driver.getWindowHandles(), ['win-1', 'win-2']);
      assert.deepEqual(wdaCalls, [['/wda/windows', 'GET']]);
    });

    it('returns an empty list when the application has no open windows', async () => {
      const {driver} = makeDriver([]);
      assert.deepEqual(await driver.getWindowHandles(), []);
    });

    it('deduplicates identifiers and filters invalid entries', async () => {
      const {driver} = makeDriver([
        makeWindow({windowId: 'win-1'}),
        makeWindow({windowId: ''}),
        makeWindow({windowId: 'win-1'}),
        {windowId: null},
        makeWindow({windowId: 'win-2'}),
      ]);

      assert.deepEqual(await driver.getWindowHandles(), ['win-1', 'win-2']);
    });

    it('returns an empty list for a non-array response', async () => {
      const {driver} = makeDriver(null);
      assert.deepEqual(await driver.getWindowHandles(), []);
    });

    it('delegates to Chromedriver in a web view context', async () => {
      const {driver, wdaCalls} = makeDriver([makeWindow({windowId: 'native-win'})]);
      const cdCalls: unknown[][] = [];
      driver.chromedriver = {
        jwproxy: {
          command: async (...args: unknown[]) => {
            cdCalls.push(args);
            return ['CDwindow-A', 'CDwindow-B'];
          },
        },
      } as any;

      assert.deepEqual(await driver.getWindowHandles(), ['CDwindow-A', 'CDwindow-B']);
      assert.deepEqual(cdCalls, [['/window/handles', 'GET']]);
      assert.deepEqual(wdaCalls, []);
    });
  });

  describe('getWindowHandle', () => {
    it('prefers the main window over focused or earlier windows', async () => {
      const {driver, wdaCalls} = makeDriver([
        makeWindow({windowId: 'win-1', isFocused: true, isMain: false}),
        makeWindow({windowId: 'win-2', isFocused: false, isMain: true}),
        makeWindow({windowId: 'win-3', isFocused: false, isMain: false}),
      ]);

      assert.equal(await driver.getWindowHandle(), 'win-2');
      assert.deepEqual(wdaCalls, [['/wda/windows', 'GET']]);
    });

    it('falls back to the first focused window when no window is marked as main', async () => {
      const {driver} = makeDriver([
        makeWindow({windowId: 'win-1', isMain: false, isFocused: false}),
        makeWindow({windowId: 'win-2', isMain: false, isFocused: true}),
        makeWindow({windowId: 'win-3', isMain: false, isFocused: true}),
      ]);

      assert.equal(await driver.getWindowHandle(), 'win-2');
    });

    it('falls back to the first window when main and focused flags are unavailable', async () => {
      const {driver} = makeDriver([
        makeWindow({windowId: 'win-1', isMain: null, isFocused: null}),
        makeWindow({windowId: 'win-2', isMain: null, isFocused: null}),
      ]);

      assert.equal(await driver.getWindowHandle(), 'win-1');
    });

    it('falls back to the first window when no window is main or focused', async () => {
      const {driver} = makeDriver([
        makeWindow({windowId: 'win-1', isMain: false, isFocused: false}),
        makeWindow({windowId: 'win-2', isMain: false, isFocused: false}),
      ]);

      assert.equal(await driver.getWindowHandle(), 'win-1');
    });

    it('throws NoSuchWindowError when no windows are open', async () => {
      const {driver} = makeDriver([]);
      await assert.rejects(driver.getWindowHandle(), errors.NoSuchWindowError);
    });

    it('throws NoSuchWindowError when all entries have invalid identifiers', async () => {
      const {driver} = makeDriver([makeWindow({windowId: ''}), {windowId: null}]);
      await assert.rejects(driver.getWindowHandle(), errors.NoSuchWindowError);
    });

    it('skips entries with invalid identifiers when selecting the active window', async () => {
      const {driver} = makeDriver([
        makeWindow({windowId: '', isMain: true}),
        makeWindow({windowId: 'win-2', isMain: false, isFocused: true}),
      ]);

      assert.equal(await driver.getWindowHandle(), 'win-2');
    });

    it('delegates to Chromedriver in a web view context', async () => {
      const {driver, wdaCalls} = makeDriver([makeWindow({windowId: 'native-win'})]);
      const cdCalls: unknown[][] = [];
      driver.chromedriver = {
        jwproxy: {
          command: async (...args: unknown[]) => {
            cdCalls.push(args);
            return 'CDwindow-A';
          },
        },
      } as any;

      assert.equal(await driver.getWindowHandle(), 'CDwindow-A');
      assert.deepEqual(cdCalls, [['/window', 'GET']]);
      assert.deepEqual(wdaCalls, []);
    });

    it('propagates errors from WDA without swallowing them', async () => {
      const driver = new Mac2Driver({} as any);
      (driver as any)._wda = {
        proxy: {
          command: async () => {
            throw new errors.UnknownError('WDA unavailable');
          },
        },
      };

      await assert.rejects(driver.getWindowHandle(), errors.UnknownError);
      await assert.rejects(driver.getWindowHandles(), errors.UnknownError);
    });
  });

  describe('command dispatch', () => {
    it('executes getWindowHandle and getWindowHandles through BaseDriver.executeCommand', async () => {
      const {driver} = makeDriver([
        makeWindow({windowId: 'win-1', isMain: false}),
        makeWindow({windowId: 'win-2', isMain: true}),
      ]);

      assert.equal(await driver.executeCommand('getWindowHandle'), 'win-2');
      assert.deepEqual(await driver.executeCommand('getWindowHandles'), ['win-1', 'win-2']);
    });
  });

  describe('proxy routing', () => {
    it('avoids proxying GET /window and GET /window/handles in the native context', () => {
      const driver = new Mac2Driver({} as any);

      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window'), true);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window/handles'), true);
    });

    it('avoids proxying with a custom basePath in the native context', () => {
      const driver = new Mac2Driver({} as any);
      driver.basePath = '/wd/hub';

      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/wd/hub/session/s1/window'), true);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/wd/hub/session/s1/window/handles'), true);
    });

    it('keeps other window endpoints proxied to WDA in the native context', () => {
      const driver = new Mac2Driver({} as any);

      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window/rect'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'POST', '/session/s1/window'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'DELETE', '/session/s1/window'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'POST', '/session/s1/window/maximize'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'POST', '/session/s1/window/minimize'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'POST', '/session/s1/window/fullscreen'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'POST', '/session/s1/window/rect'), false);
    });

    it('leaves WEBVIEW_NO_PROXY untouched so web view window routes go to Chromedriver', () => {
      const driver = new Mac2Driver({} as any);
      driver.chromedriver = {} as any;

      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window/handles'), false);
      assert.ok(
        !driver.getProxyAvoidList('s1').some(([, re]) => String(re).includes('window')),
        'WEBVIEW_NO_PROXY must not intercept window routes',
      );
    });
  });
});
