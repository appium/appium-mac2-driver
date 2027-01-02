import assert from 'node:assert/strict';
import {EventEmitter} from 'node:events';
import {describe, it} from 'node:test';

import {errors} from 'appium/driver.js';

import {macosGetClipboard} from '../../lib/commands/clipboard.js';
import {
  getChromedriverOpts,
  getSessionTimeouts,
  getContexts,
  prepareWebviewLaunch,
  setContext,
  switchToPage,
} from '../../lib/commands/context.js';
import {execute} from '../../lib/commands/execute.js';
import {findElOrEls} from '../../lib/commands/find.js';
import {Mac2Driver} from '../../lib/driver.js';

function makeDriver(opts: Record<string, unknown> = {webviewEnabled: true}) {
  const driver = new Mac2Driver({} as any);
  driver.opts = opts as any;
  return driver;
}

describe('webview contexts', () => {
  describe('prepareWebviewLaunch', () => {
    it('leaves caps untouched when web views are disabled', async () => {
      const caps = {arguments: ['-a']};
      const result = await prepareWebviewLaunch(caps);
      assert.equal(result.caps, caps);
      assert.equal(result.port, null);
    });

    it('appends the debugging flag with the requested port', async () => {
      const caps = {webviewEnabled: true, webviewDevtoolsPort: 9333, arguments: ['-a']};
      const result = await prepareWebviewLaunch(caps);
      assert.deepEqual(result.caps.arguments, ['-a', '--remote-debugging-port=9333']);
      assert.equal(result.port, 9333);
      assert.deepEqual(caps.arguments, ['-a'], 'must not mutate the original caps');
    });

    it('picks a free port when none is given', async () => {
      const result = await prepareWebviewLaunch({webviewEnabled: true});
      assert.ok(result.port);
      assert.deepEqual(result.caps.arguments, [`--remote-debugging-port=${result.port}`]);
    });

    it('removes the value of a standalone debugging flag', async () => {
      const caps = {
        webviewEnabled: true,
        webviewDevtoolsPort: 9555,
        arguments: ['--remote-debugging-port', '9444', '-a', '--remote-debugging-port'],
      };
      const result = await prepareWebviewLaunch(caps);
      assert.deepEqual(result.caps.arguments, ['-a', '--remote-debugging-port=9555']);
    });

    it('replaces a debugging flag supplied by the user', async () => {
      const caps = {
        webviewEnabled: true,
        webviewDevtoolsPort: 9555,
        arguments: ['--remote-debugging-port=9444', '-a'],
      };
      const result = await prepareWebviewLaunch(caps);
      assert.deepEqual(result.caps.arguments, ['-a', '--remote-debugging-port=9555']);
      assert.equal(result.port, 9555);
    });
  });

  describe('getContexts', () => {
    it('returns only NATIVE_APP when web views are disabled', async () => {
      const driver = makeDriver({});
      assert.deepEqual(await getContexts.call(driver), ['NATIVE_APP']);
    });

    it('lists the pages as WEBVIEW_<id>', async () => {
      const driver = makeDriver();
      driver.getWebViewDetails = (async () => ({port: 1, pages: [{id: 'A', type: 'page'}]})) as any;
      assert.deepEqual(await getContexts.call(driver), ['NATIVE_APP', 'WEBVIEW_A']);
    });
  });

  describe('setContext', () => {
    it('rejects an unknown web view', async () => {
      const driver = makeDriver();
      driver.getWebViewDetails = (async () => ({port: 1, pages: []})) as any;
      await assert.rejects(setContext.call(driver, 'WEBVIEW_X'), /Web view not found/);
    });

    it('rejects Microsoft Edge web views', async () => {
      const driver = makeDriver();
      driver.getWebViewDetails = (async () => ({
        port: 1,
        info: {Browser: 'Edg/150.0.0.1'},
        pages: [{id: 'A', type: 'page', webSocketDebuggerUrl: 'ws://127.0.0.1:1/devtools/page/A'}],
      })) as any;
      await assert.rejects(setContext.call(driver, 'WEBVIEW_A'), /Edge/);
    });

    it('requires webviewEnabled', async () => {
      await assert.rejects(setContext.call(makeDriver({}), 'WEBVIEW_X'), /webviewEnabled/);
    });

    describe('reusing Chromedriver', () => {
      const BROWSER = 'Chrome/150.0.0.1';

      class FakeChromedriver extends EventEmitter {
        chromedriver?: string;
        stopCalls = 0;
        commands: [string, string, unknown][] = [];
        /** Makes the commands that select a window fail with it */
        switchError?: Error;

        constructor(
          readonly opts: Record<string, any> = {},
          private readonly startError?: Error,
        ) {
          super();
        }

        jwproxy = {
          command: async (url: string, method: string, body?: unknown) => {
            this.commands.push([url, method, body]);
            if (this.switchError && url.startsWith('/window')) {
              throw this.switchError;
            }
            return url === '/window/handles' ? ['CDwindow-A', 'CDwindow-B'] : null;
          },
        };

        async start() {
          if (this.startError) {
            throw this.startError;
          }
          this.chromedriver = '/found/chromedriver';
        }

        async stop() {
          this.stopCalls++;
        }
      }

      /** @param startErrors - What the Chromedrivers that the driver creates fail to start with, in turn */
      function makeWebviewDriver(extraOpts: Record<string, unknown> = {}, startErrors: (Error | undefined)[] = []) {
        const driver = makeDriver({webviewEnabled: true, ...extraOpts});
        driver.getWebViewDetails = (async () => ({
          port: 1,
          info: {Browser: BROWSER},
          pages: [
            {id: 'A', type: 'page', webSocketDebuggerUrl: 'ws://127.0.0.1:1/devtools/page/A'},
            {id: 'B', type: 'page', webSocketDebuggerUrl: 'ws://127.0.0.1:1/devtools/page/B'},
          ],
        })) as any;
        const created: FakeChromedriver[] = [];
        driver._createChromedriver = ((opts: Record<string, any>) => {
          const cd = new FakeChromedriver(opts, startErrors[created.length]);
          created.push(cd);
          return cd as any;
        }) as any;
        return {driver, created};
      }

      /** A driver that is in the context of page A, served by the first Chromedriver that it started */
      async function inPageA(extraOpts: Record<string, unknown> = {}, startErrors: (Error | undefined)[] = []) {
        const ctx = makeWebviewDriver(extraOpts, startErrors);
        await setContext.call(ctx.driver, 'WEBVIEW_A');
        return {...ctx, first: ctx.created[0]};
      }

      const windowCommands = (id: string) => [
        ['/window/handles', 'GET', undefined],
        ['/window', 'POST', {handle: `CDwindow-${id}`}],
      ];

      it('starts a Chromedriver with its own port and the session timeouts', async () => {
        const {first, driver} = await inPageA();
        assert.equal(driver.chromedriver, first);
        assert.match(first.opts.port, /^\d+$/);
        assert.deepEqual(first.commands.slice(0, 2), windowCommands('A'));
        assert.equal(first.commands[2][0], '/timeouts');
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_A');
      });

      it('selects the page again if it is the current one', async () => {
        const {driver, created, first} = await inPageA();
        first.commands.length = 0;
        await setContext.call(driver, 'WEBVIEW_A');
        assert.deepEqual(first.commands, windowCommands('A'));
        assert.equal(created.length, 1);
        assert.equal(first.stopCalls, 0);
      });

      it('switches the page without restarting Chromedriver', async () => {
        const {driver, created, first} = await inPageA();
        first.commands.length = 0;
        await setContext.call(driver, 'WEBVIEW_B');
        assert.deepEqual(first.commands, windowCommands('B'));
        assert.equal(created.length, 1);
        assert.equal(first.stopCalls, 0);
        assert.equal(driver.chromedriver, first);
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_B');
      });

      it('does not start another Chromedriver for a page that it does not see', async () => {
        const {driver, created, first} = await inPageA();
        first.switchError = new errors.NoSuchWindowError('gone');
        await assert.rejects(setContext.call(driver, 'WEBVIEW_B'), /gone/);
        assert.equal(created.length, 1);
        assert.equal(first.stopCalls, 0);
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_A');
      });

      it('replaces Chromedriver if it cannot switch, and stops the old one in the background', async () => {
        const {driver, created, first} = await inPageA();
        first.switchError = new Error('boom');
        await setContext.call(driver, 'WEBVIEW_B');
        assert.equal(created.length, 2);
        assert.equal(driver.chromedriver, created[1]);
        assert.deepEqual(created[1].commands.slice(0, 2), windowCommands('B'));
        assert.notEqual(created[1].opts.port, first.opts.port);
        assert.equal(first.stopCalls, 1);
        assert.equal(created[1].stopCalls, 0);
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_B');
      });

      it('keeps the current Chromedriver if the replacement cannot start', async () => {
        // The second start fails with the cached executable, and again without it
        const failure = new Error('start failed');
        const {driver, created, first} = await inPageA({}, [undefined, failure, failure]);
        first.switchError = new Error('boom');
        await assert.rejects(setContext.call(driver, 'WEBVIEW_B'), /start failed/);
        assert.equal(created.length, 3);
        assert.equal(first.stopCalls, 0);
        assert.deepEqual([created[1].stopCalls, created[2].stopCalls], [1, 1]);
        assert.equal(driver.chromedriver, first);
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_A');
      });

      it('ignores the exit of a replaced Chromedriver, but not of the current one', async () => {
        const {driver, created, first} = await inPageA();
        first.switchError = new Error('boom');
        await setContext.call(driver, 'WEBVIEW_B');
        const [, second] = created;
        first.emit('stateChanged', {state: 'stopped'});
        assert.equal(driver.chromedriver, second);
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_B');
        second.emit('stateChanged', {state: 'stopped'});
        assert.equal(driver.chromedriver, null);
        assert.equal(await driver.getCurrentContext(), 'NATIVE_APP');
      });

      it('reuses the executable that was found for the browser', async () => {
        const {driver, created, first} = await inPageA();
        assert.equal(first.opts.executable, undefined);
        first.switchError = new Error('boom');
        await setContext.call(driver, 'WEBVIEW_B');
        assert.equal(created[1].opts.executable, '/found/chromedriver');
      });

      it('does not cache an executable that the user supplied', async () => {
        const {driver, created, first} = await inPageA({chromedriverExecutable: '/mine/chromedriver'});
        assert.equal(first.opts.executable, '/mine/chromedriver');
        first.switchError = new Error('boom');
        await setContext.call(driver, 'WEBVIEW_B');
        assert.equal(created[1].opts.executable, '/mine/chromedriver');
        assert.equal(driver._getCachedChromedriverExecutable(BROWSER), undefined);
      });

      it('keeps the cached executable if the page is missing after Chromedriver started', async () => {
        const {driver, created, first} = await inPageA();
        await setContext.call(driver, 'NATIVE_APP');
        // CDP lists the page, but the new Chromedriver does not see it among its windows
        const create = driver._createChromedriver.bind(driver);
        driver._createChromedriver = ((opts: Record<string, any>) => {
          const cd = create(opts) as unknown as FakeChromedriver;
          cd.switchError = new errors.NoSuchWindowError('gone');
          return cd as any;
        }) as any;
        await assert.rejects(setContext.call(driver, 'WEBVIEW_B'), /gone/);
        assert.equal(created.length, 2);
        assert.equal(created[1].opts.executable, '/found/chromedriver');
        assert.equal(created[1].stopCalls, 1);
        assert.equal(driver._getCachedChromedriverExecutable(BROWSER), '/found/chromedriver');
        assert.equal(first.stopCalls, 1);
      });

      it('looks for the executable again if the cached one does not start', async () => {
        const {driver, created, first} = await inPageA({}, [undefined, new Error('no such file')]);
        first.switchError = new Error('boom');
        await setContext.call(driver, 'WEBVIEW_B');
        assert.equal(created.length, 3);
        assert.equal(created[1].opts.executable, '/found/chromedriver');
        assert.equal(created[2].opts.executable, undefined);
        assert.equal(driver.chromedriver, created[2]);
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_B');
      });

      it('keeps the cached executable on NATIVE_APP, and forgets it on session teardown', async () => {
        const {driver} = await inPageA();
        await setContext.call(driver, 'NATIVE_APP');
        assert.equal(driver._getCachedChromedriverExecutable(BROWSER), '/found/chromedriver');
        await driver.deleteSession();
        assert.equal(driver._getCachedChromedriverExecutable(BROWSER), undefined);
      });

      it('stops a replaced Chromedriver in the background and waits for it on stop', async () => {
        const driver = makeDriver();
        let release!: () => void;
        let stopped = false;
        driver.chromedriver = {
          stop: async () => {
            await new Promise<void>((resolve) => (release = resolve));
            stopped = true;
          },
        } as any;
        driver._replaceChromedriver(new FakeChromedriver() as any, 'WEBVIEW_B');
        await new Promise((resolve) => setImmediate(resolve));
        assert.equal(stopped, false);
        const stopping = driver.stopChromedriver();
        release();
        await stopping;
        assert.equal(stopped, true);
      });

      it('does not fail if a replaced Chromedriver cannot be stopped', async () => {
        const driver = makeDriver();
        driver.chromedriver = {
          stop: async () => {
            throw new Error('boom');
          },
        } as any;
        driver._replaceChromedriver(new FakeChromedriver() as any, 'WEBVIEW_B');
        await driver.stopChromedriver();
      });

      it('stops a Chromedriver that finishes starting after deleteSession begins', async () => {
        const {driver, created} = makeWebviewDriver();
        const startGate = Promise.withResolvers<void>();
        const started = Promise.withResolvers<void>();
        const stopGate = Promise.withResolvers<void>();
        let stopCompleted = false;
        const create = driver._createChromedriver.bind(driver);
        driver._createChromedriver = ((opts: Record<string, any>) => {
          const cd = create(opts) as unknown as FakeChromedriver;
          const origStart = cd.start.bind(cd);
          cd.start = async () => {
            started.resolve();
            await startGate.promise;
            await origStart();
          };
          cd.stop = async () => {
            cd.stopCalls++;
            await stopGate.promise;
            stopCompleted = true;
          };
          return cd as any;
        }) as any;

        const switching = setContext.call(driver, 'WEBVIEW_A');
        await started.promise;
        let deleteSettled = false;
        const deleting = driver.deleteSession().then(() => {
          deleteSettled = true;
        });
        await Promise.resolve();
        assert.equal(deleteSettled, false);
        startGate.resolve();
        await Promise.resolve();
        assert.equal(stopCompleted, false);
        assert.equal(deleteSettled, false);
        stopGate.resolve();

        await assert.rejects(switching, {name: 'NoSuchDriverError'});
        await deleting;
        assert.equal(deleteSettled, true);
        assert.equal(created.length, 1);
        assert.equal(created[0].stopCalls, 1);
        assert.equal(stopCompleted, true);
        assert.equal(created[0].commands.length, 0);
        assert.equal(driver.chromedriver, null);
        assert.equal(await driver.getCurrentContext(), 'NATIVE_APP');
      });

      it('does not supersede an in-flight switch when given an invalid web view name', async () => {
        const {driver, created} = makeWebviewDriver();
        const startGate = Promise.withResolvers<void>();
        const started = Promise.withResolvers<void>();
        const create = driver._createChromedriver.bind(driver);
        driver._createChromedriver = ((opts: Record<string, any>) => {
          const cd = create(opts) as unknown as FakeChromedriver;
          const origStart = cd.start.bind(cd);
          cd.start = async () => {
            started.resolve();
            await startGate.promise;
            await origStart();
          };
          return cd as any;
        }) as any;

        const switching = setContext.call(driver, 'WEBVIEW_A');
        await started.promise;
        await assert.rejects(setContext.call(driver, 'WEBVIEW_bogus'), /Web view not found/);
        startGate.resolve();
        await switching;

        assert.equal(created.length, 1);
        assert.equal(created[0].stopCalls, 0);
        assert.equal(driver.chromedriver, created[0]);
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_A');
      });

      it('throws NoSuchDriverError when switchToPage fails during session deletion', async () => {
        const {driver, created} = makeWebviewDriver();
        const pageGate = Promise.withResolvers<void>();
        const pageStarted = Promise.withResolvers<void>();
        const create = driver._createChromedriver.bind(driver);
        driver._createChromedriver = ((opts: Record<string, any>) => {
          const cd = create(opts) as unknown as FakeChromedriver;
          const origCmd = cd.jwproxy.command.bind(cd.jwproxy);
          cd.jwproxy.command = async (url: string, method: string, body?: unknown) => {
            if (url === '/window/handles') {
              pageStarted.resolve();
              await pageGate.promise;
              throw new Error('window lookup failed');
            }
            return await origCmd(url, method, body);
          };
          return cd as any;
        }) as any;

        const switching = setContext.call(driver, 'WEBVIEW_A');
        await pageStarted.promise;
        const deleting = driver.deleteSession();
        pageGate.resolve();

        await assert.rejects(switching, {name: 'NoSuchDriverError'});
        await deleting;
        assert.equal(created.length, 1);
        assert.equal(created[0].stopCalls, 1);
        assert.equal(driver.chromedriver, null);
      });

      it('stops a Chromedriver that finishes starting after switching back to NATIVE_APP', async () => {
        const {driver, created} = makeWebviewDriver();
        const startGate = Promise.withResolvers<void>();
        const started = Promise.withResolvers<void>();
        const create = driver._createChromedriver.bind(driver);
        driver._createChromedriver = ((opts: Record<string, any>) => {
          const cd = create(opts) as unknown as FakeChromedriver;
          const origStart = cd.start.bind(cd);
          cd.start = async () => {
            started.resolve();
            await startGate.promise;
            await origStart();
          };
          return cd as any;
        }) as any;

        const switching = setContext.call(driver, 'WEBVIEW_A');
        await started.promise;
        await setContext.call(driver, 'NATIVE_APP');
        startGate.resolve();
        await switching;

        assert.equal(created.length, 1);
        assert.equal(created[0].stopCalls, 1);
        assert.equal(driver.chromedriver, null);
        assert.equal(await driver.getCurrentContext(), 'NATIVE_APP');
      });

      it('discards an older WEBVIEW switch that finishes after a newer one', async () => {
        const {driver, created} = makeWebviewDriver();
        const firstGate = Promise.withResolvers<void>();
        const firstStarted = Promise.withResolvers<void>();
        const secondStarted = Promise.withResolvers<void>();
        const create = driver._createChromedriver.bind(driver);
        driver._createChromedriver = ((opts: Record<string, any>) => {
          const index = created.length;
          const cd = create(opts) as unknown as FakeChromedriver;
          const origStart = cd.start.bind(cd);
          cd.start = async () => {
            if (index === 0) {
              firstStarted.resolve();
              await firstGate.promise;
            } else {
              secondStarted.resolve();
            }
            await origStart();
          };
          return cd as any;
        }) as any;

        const firstSwitch = setContext.call(driver, 'WEBVIEW_A');
        await firstStarted.promise;
        const secondSwitch = setContext.call(driver, 'WEBVIEW_B');
        await secondStarted.promise;
        await secondSwitch;
        firstGate.resolve();
        await firstSwitch;

        assert.equal(created.length, 2);
        assert.equal(created[0].stopCalls, 1);
        assert.equal(created[0].commands.length, 0);
        assert.equal(created[1].stopCalls, 0);
        assert.equal(driver.chromedriver, created[1]);
        assert.equal(await driver.getCurrentContext(), 'WEBVIEW_B');
      });

      it('does not forget the cached executable or retry when a superseded start fails', async () => {
        const {driver, created} = await inPageA();
        await setContext.call(driver, 'NATIVE_APP');
        const failGate = Promise.withResolvers<void>();
        const failedStart = Promise.withResolvers<void>();
        const create = driver._createChromedriver.bind(driver);
        driver._createChromedriver = ((opts: Record<string, any>) => {
          const cd = create(opts) as unknown as FakeChromedriver;
          cd.start = async () => {
            failedStart.resolve();
            await failGate.promise;
            throw new Error('stale start failed');
          };
          return cd as any;
        }) as any;

        const switching = setContext.call(driver, 'WEBVIEW_B');
        await failedStart.promise;
        await setContext.call(driver, 'NATIVE_APP');
        failGate.resolve();
        await switching;

        assert.equal(created.length, 2);
        assert.equal(driver._getCachedChromedriverExecutable(BROWSER), '/found/chromedriver');
      });
    });

    it('stops Chromedriver and switches the proxy back on NATIVE_APP', async () => {
      const driver = makeDriver();
      let stopped = 0;
      driver.chromedriver = {
        stop: async () => {
          stopped++;
        },
      } as any;
      driver._currentContext = 'WEBVIEW_A';
      await setContext.call(driver, 'NATIVE_APP');
      assert.equal(stopped, 1);
      assert.equal(driver.chromedriver, null);
      assert.equal(await driver.getCurrentContext(), 'NATIVE_APP');
    });
  });

  describe('getChromedriverOpts', () => {
    const details = {port: 1, pages: [], info: {Browser: 'Chrome/150.0.0.1'}};

    it('does not download Chromedriver unless the feature is enabled', () => {
      const driver = makeDriver();
      driver.isFeatureEnabled = () => false;
      assert.equal(getChromedriverOpts.call(driver, details).isAutodownloadEnabled, false);
      driver.isFeatureEnabled = (name: string) => name === 'chromedriver_autodownload';
      assert.equal(getChromedriverOpts.call(driver, details).isAutodownloadEnabled, true);
    });

    it('uses the capabilities when provided', () => {
      const driver = makeDriver({
        webviewEnabled: true,
        chromedriverExecutable: '/bin/cd',
        chromedriverExecutableDir: '/cds',
      });
      const opts = getChromedriverOpts.call(driver, details);
      assert.equal(opts.executable, '/bin/cd');
      assert.equal(opts.executableDir, '/cds');
    });

    it('falls back to the default dir when no capabilities are provided', () => {
      const opts = getChromedriverOpts.call(makeDriver(), details);
      assert.equal(opts.executable, undefined);
      assert.match(String(opts.executableDir), /chromedriver$/);
    });
  });

  describe('switchToPage', () => {
    function makeChromedriver(handles: string[]) {
      const calls: unknown[][] = [];
      const cd = {
        jwproxy: {
          command: async (...args: unknown[]) => {
            calls.push(args);
            return args[0] === '/window/handles' ? handles : null;
          },
        },
      } as any;
      return {cd, calls};
    }

    it('selects the requested page among several', async () => {
      const {cd, calls} = makeChromedriver(['PAGE_A', 'PAGE_B']);
      await switchToPage(cd, 'PAGE_B');
      assert.deepEqual(calls[1], ['/window', 'POST', {handle: 'PAGE_B'}]);
    });

    it('fails if Chromedriver does not see the page', async () => {
      const {cd} = makeChromedriver(['PAGE_A']);
      await assert.rejects(switchToPage(cd, 'PAGE_B'), /does not see the web view/);
    });
  });

  describe('timeouts', () => {
    function withChromedriver(driver: Mac2Driver) {
      const calls: unknown[][] = [];
      driver.chromedriver = {
        jwproxy: {
          command: async (...args: unknown[]) => {
            calls.push(args);
          },
        },
      } as any;
      return calls;
    }

    it('keeps the implicit wait in the driver and mirrors it to Chromedriver', async () => {
      const driver = makeDriver();
      const calls = withChromedriver(driver);
      await driver.timeouts(undefined, undefined, undefined, undefined, 5000);
      assert.equal(driver.implicitWaitMs, 5000);
      assert.deepEqual(calls, [['/timeouts', 'POST', {implicit: 5000}]]);
    });

    it('forwards page load and script timeouts to Chromedriver', async () => {
      const driver = makeDriver();
      const calls = withChromedriver(driver);
      await driver.timeouts(undefined, undefined, 3000, 4000);
      assert.deepEqual(calls, [
        ['/timeouts', 'POST', {script: 3000}],
        ['/timeouts', 'POST', {pageLoad: 4000}],
      ]);
    });

    it('keeps explicit null timeouts for the next Chromedriver', async () => {
      const driver = makeDriver();
      withChromedriver(driver);
      await driver.timeouts(undefined, undefined, null, 4000, 5000);
      assert.deepEqual(getSessionTimeouts.call(driver), {implicit: 5000, pageLoad: 4000, script: null});
    });

    it('does not support page load timeouts natively', async () => {
      await assert.rejects(makeDriver().timeouts(undefined, undefined, undefined, 4000), /Not implemented/);
    });

    it('rejects unknown legacy timeout types', async () => {
      const driver = makeDriver();
      withChromedriver(driver);
      await assert.rejects(driver.timeouts('random timeout', 42), /not supported/);
    });

    it('mirrors legacy timeouts to Chromedriver', async () => {
      const driver = makeDriver();
      const calls = withChromedriver(driver);
      await driver.timeouts('implicit', 5000);
      assert.deepEqual(calls, [['/timeouts', 'POST', {implicit: 5000}]]);
    });

    it('routes POST timeouts to the driver in a web view', () => {
      const driver = makeDriver();
      driver.chromedriver = {} as any;
      assert.ok(driver.getProxyAvoidList('s').some(([method, re]) => method === 'POST' && /timeouts/.test(String(re))));
    });
  });

  describe('proxy routing', () => {
    it('executes macos: scripts natively and other scripts in the page', async () => {
      const driver = makeDriver();
      const native: unknown[][] = [];
      const web: unknown[][] = [];
      driver.executeMethod = (async (...args: unknown[]) => {
        native.push(args);
      }) as any;
      driver.chromedriver = {
        jwproxy: {
          command: async (...args: unknown[]) => {
            web.push(args);
          },
        },
      } as any;
      await execute.call(driver, 'macos: click', [{x: 1}]);
      await execute.call(driver, '  macos:click', [{x: 2}]);
      await execute.call(driver, 'return 1', []);
      assert.deepEqual(native, [
        ['macos: click', [{x: 1}]],
        ['macos: click', [{x: 2}]],
      ]);
      assert.deepEqual(web, [['/execute/sync', 'POST', {script: 'return 1', args: []}]]);
    });

    it('keeps native clipboard commands on WDA in a web view', async () => {
      const driver = makeDriver();
      const calls: unknown[][] = [];
      (driver as any)._wda = {
        proxy: {
          command: async (...args: unknown[]) => {
            calls.push(args);
            return 'Zm9v';
          },
        },
      } as any;
      driver.chromedriver = {jwproxy: {command: async () => assert.fail('must stay native')}} as any;
      assert.equal(await macosGetClipboard.call(driver, 'plaintext'), 'Zm9v');
      assert.equal(calls[0][0], '/wda/getPasteboard');
    });

    it('sends find and timeout reads to Chromedriver only in a web view', () => {
      const driver = makeDriver();
      const routes = (list: ReturnType<Mac2Driver['getProxyAvoidList']>) =>
        list.map(([method, re]) => `${method} ${String(re)}`);
      const native = routes(driver.getProxyAvoidList('s'));
      driver.chromedriver = {} as any;
      const web = routes(driver.getProxyAvoidList('s'));
      assert.ok(native.some((r) => r.startsWith('GET') && r.includes('timeouts')));
      assert.ok(!web.some((r) => r.startsWith('GET') && r.includes('timeouts')));
      assert.ok(!web.some((r) => r.includes('element')));
      assert.ok(web.some((r) => r.includes('context')));
    });

    it('finds elements through Chromedriver in a web view', async () => {
      const driver = makeDriver();
      const calls: unknown[][] = [];
      driver.chromedriver = {
        jwproxy: {
          command: async (...args: unknown[]) => {
            calls.push(args);
            return [];
          },
        },
      } as any;
      await findElOrEls.call(driver, 'css selector', '#b', true);
      assert.deepEqual(calls, [['/elements', 'POST', {using: 'css selector', value: '#b'}]]);
    });

    it('stops Chromedriver on session teardown', async () => {
      const driver = makeDriver();
      let stopped = false;
      driver.chromedriver = {
        stop: async () => {
          stopped = true;
        },
      } as any;
      await driver.deleteSession();
      assert.ok(stopped);
      assert.equal(driver.chromedriver, null);
    });
  });
});
