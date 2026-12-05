import assert from 'node:assert/strict';
import {describe, it} from 'node:test';

import {errors} from 'appium/driver.js';

import {Mac2Driver} from '../../lib/driver.js';

function makeDriver(response: unknown) {
  const driver = new Mac2Driver({} as any);
  const wdaCalls: unknown[][] = [];
  (driver as any)._wda = {
    proxy: {
      command: async (...args: unknown[]) => {
        wdaCalls.push(args);
        return response;
      },
    },
  };
  return {driver, wdaCalls};
}

describe('window handles', () => {
  describe('getWindowHandle', () => {
    it('proxies GET /window to WDA in the native context', async () => {
      const {driver, wdaCalls} = makeDriver('handle-1');

      assert.equal(await driver.getWindowHandle(), 'handle-1');
      assert.deepEqual(wdaCalls, [['/window', 'GET', null]]);
    });

    it('proxies GET /window to Chromedriver in a web view context', async () => {
      const {driver, wdaCalls} = makeDriver('native-handle');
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
      assert.deepEqual(cdCalls, [['/window', 'GET', null]]);
      assert.deepEqual(wdaCalls, []);
    });

    it('propagates errors from WDA without swallowing them', async () => {
      const driver = new Mac2Driver({} as any);
      (driver as any)._wda = {
        proxy: {
          command: async () => {
            throw new errors.NoSuchWindowError('No open windows');
          },
        },
      };

      await assert.rejects(driver.getWindowHandle(), errors.NoSuchWindowError);
    });
  });

  describe('getWindowHandles', () => {
    it('proxies GET /window/handles to WDA in the native context', async () => {
      const {driver, wdaCalls} = makeDriver(['handle-1', 'handle-2']);

      assert.deepEqual(await driver.getWindowHandles(), ['handle-1', 'handle-2']);
      assert.deepEqual(wdaCalls, [['/window/handles', 'GET', null]]);
    });

    it('proxies GET /window/handles to Chromedriver in a web view context', async () => {
      const {driver, wdaCalls} = makeDriver(['native-handle']);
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
      assert.deepEqual(cdCalls, [['/window/handles', 'GET', null]]);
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

      await assert.rejects(driver.getWindowHandles(), errors.UnknownError);
    });
  });

  describe('command dispatch', () => {
    it('executes getWindowHandle and getWindowHandles through BaseDriver.executeCommand', async () => {
      const driver = new Mac2Driver({} as any);
      const wdaCalls: unknown[][] = [];
      (driver as any)._wda = {
        proxy: {
          command: async (url: string, method: string, body: unknown) => {
            wdaCalls.push([url, method, body]);
            return url === '/window' ? 'handle-1' : ['handle-1', 'handle-2'];
          },
        },
      };

      assert.equal(await driver.executeCommand('getWindowHandle'), 'handle-1');
      assert.deepEqual(await driver.executeCommand('getWindowHandles'), ['handle-1', 'handle-2']);
      assert.deepEqual(wdaCalls, [
        ['/window', 'GET', null],
        ['/window/handles', 'GET', null],
      ]);
    });
  });

  describe('proxy routing', () => {
    it('proxies GET /window and GET /window/handles directly to WDA in the native context', () => {
      const driver = new Mac2Driver({} as any);

      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window/handles'), false);
    });

    it('proxies GET /window and GET /window/handles with a custom basePath', () => {
      const driver = new Mac2Driver({} as any);
      driver.basePath = '/wd/hub';

      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/wd/hub/session/s1/window'), false);
      assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/wd/hub/session/s1/window/handles'), false);
    });

    it('keeps all window endpoints proxied in native and web view contexts', () => {
      const driver = new Mac2Driver({} as any);

      for (const isWebview of [false, true]) {
        driver.chromedriver = isWebview ? ({} as any) : null;
        assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window'), false);
        assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window/handles'), false);
        assert.equal(driver.proxyRouteIsAvoided('s1', 'GET', '/session/s1/window/rect'), false);
        assert.equal(driver.proxyRouteIsAvoided('s1', 'POST', '/session/s1/window'), false);
        assert.equal(driver.proxyRouteIsAvoided('s1', 'DELETE', '/session/s1/window'), false);
        assert.ok(
          !driver.getProxyAvoidList('s1').some(([, re]) => String(re).includes('window')),
          'proxy avoid list must not intercept window routes',
        );
      }
    });
  });
});
