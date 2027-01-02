import type {
  RouteMatcher,
  HTTPMethod,
  HTTPBody,
  DefaultCreateSessionResult,
  InitialOpts,
  StringRecord,
  ExternalDriver,
  TimeoutValue,
} from '@appium/types';
import {Chromedriver} from 'appium-chromedriver';
import type {ChromedriverOpts} from 'appium-chromedriver';
import {BaseDriver, DeviceSettings, errors} from 'appium/driver.js';

import {MAC2_CONSTRAINTS, type Mac2Constraints} from './capabilities/constraints.js';
import {isAppleScriptCapability, validateSessionCapabilities} from './capabilities/session.js';
import type {AppleScriptCapability, Mac2DriverCaps, Mac2DriverOpts, W3CMac2DriverCaps} from './capabilities/types.js';
import {macosLaunchApp, macosActivateApp, macosTerminateApp, macosQueryAppState} from './commands/app-management.js';
import {macosExecAppleScript} from './commands/applescript.js';
import {macosPerformAccessibilityAudit} from './commands/audit.js';
import {macosGetClipboard, macosSetClipboard} from './commands/clipboard.js';
import {
  getCurrentContext,
  getContexts,
  setContext,
  getWebViewDetails,
  macosGetContexts,
  prepareWebviewLaunch,
} from './commands/context.js';
import {execute} from './commands/execute.js';
import {findElOrEls} from './commands/find.js';
import {
  macosSetValue,
  macosClick,
  macosScroll,
  macosSwipe,
  macosRightClick,
  macosHover,
  macosDoubleClick,
  macosClickAndDrag,
  macosClickAndDragAndHold,
  macosKeys,
  macosPressAndHold,
  macosTap,
  macosDoubleTap,
  macosPressAndDrag,
  macosPressAndDragAndHold,
} from './commands/gestures.js';
import {
  macosStartNativeScreenRecording,
  macosGetNativeScreenRecordingInfo,
  macosStopNativeScreenRecording,
  macosListDisplays,
  NativeVideoChunksBroadcaster,
} from './commands/native-record-screen.js';
import {macosDeepLink} from './commands/navigation.js';
import {
  startRecordingScreen,
  stopRecordingScreen,
  macosStartRecordingScreen,
  macosStopRecordingScreen,
  type ScreenRecorder,
} from './commands/record-screen.js';
import {macosScreenshots} from './commands/screenshots.js';
import {macosSource} from './commands/source.js';
import {getWindowHandle, getWindowHandles, macosListWindows, macosAdjustWindow} from './commands/windows.js';
import {executeMethodMap} from './execute-method-map.js';
import {log} from './logger.js';
import {newMethodMap} from './method-map.js';
import {sessionClaimHandler} from './session-claim-handler.js';
import {WDA_MAC_SERVER, type WDAMacServer} from './wda-mac.js';

const NO_PROXY: RouteMatcher[] = [
  ['GET', new RegExp('^/session/[^/]+/appium')],
  ['POST', new RegExp('^/session/[^/]+/appium')],
  ['GET', new RegExp('^/session/[^/]+/context')],
  ['POST', new RegExp('^/session/[^/]+/context')],
  ['POST', new RegExp('^/session/[^/]+/element/[^/]+/elements?$')],
  ['POST', new RegExp('^/session/[^/]+/elements?$')],
  ['POST', new RegExp('^/session/[^/]+/execute')],
  ['POST', new RegExp('^/session/[^/]+/execute/sync')],
  ['GET', new RegExp('^/session/[^/]+/timeouts$')],
  ['POST', new RegExp('^/session/[^/]+/timeouts$')],
];

// In a web view everything but these routes goes to Chromedriver, including find and timeouts
const WEBVIEW_NO_PROXY: RouteMatcher[] = [
  ['GET', new RegExp('^/session/[^/]+/appium')],
  ['POST', new RegExp('^/session/[^/]+/appium')],
  ['GET', new RegExp('^/session/[^/]+/context')],
  ['POST', new RegExp('^/session/[^/]+/context')],
  ['POST', new RegExp('^/session/[^/]+/execute')],
  ['POST', new RegExp('^/session/[^/]+/execute/sync')],
  // Handled by the driver to keep the session timeouts across contexts
  ['POST', new RegExp('^/session/[^/]+/timeouts$')],
];

export class Mac2Driver
  extends BaseDriver<Mac2Constraints, StringRecord>
  implements ExternalDriver<Mac2Constraints, string, StringRecord>
{
  static newMethodMap = newMethodMap;
  static executeMethodMap = executeMethodMap;

  _videoChunksBroadcaster!: NativeVideoChunksBroadcaster;
  _screenRecorder: ScreenRecorder | null = null;
  public proxyReqRes!: (...args: any) => any;

  chromedriver: Chromedriver | null = null;
  _currentContext: string | null = null;
  /** The executable the driver resolved for a browser, so the next Chromedriver for it skips the lookup */
  private _foundChromedriver: {browser: string; executable: string} | null = null;
  /** Replaced Chromedrivers that are being stopped in the background */
  private readonly _stoppingChromedrivers = new Set<Promise<void>>();
  /** Context switches currently starting or configuring a Chromedriver */
  private readonly _inFlightContextSwitches = new Set<Promise<void>>();
  private _contextSwitchGeneration = 0;
  private _isDeletingSession = false;
  _webviewDevtoolsPort: number | null = null;

  private isProxyActive: boolean = false;
  private _wda: WDAMacServer | null = null;
  private _wdaSessionId: string | null = null;
  private _hasClaimedHost: boolean = false;

  constructor(opts: InitialOpts = {} as InitialOpts) {
    super(opts);
    this.desiredCapConstraints = structuredClone(MAC2_CONSTRAINTS);
    this.locatorStrategies = [
      'id',
      'name',
      'accessibility id',

      'xpath',

      'class name',

      '-ios predicate string',
      'predicate string',

      '-ios class chain',
      'class chain',
    ];
    this.resetState();
    this.initSettings();
  }

  get wda(): WDAMacServer {
    if (!this._wda) {
      throw new Error('WDA server is not initialized');
    }
    // The WDA server is shared and only supports a single session, so a newer
    // session replaces this one. Never send commands on its behalf after that.
    if (this._wdaSessionId && !this._wda.isSessionActive(this._wdaSessionId)) {
      throw new errors.NoSuchDriverError(
        'This session has been replaced by a newer one, because this driver only supports a single session',
      );
    }
    return this._wda;
  }

  async onSettingsUpdate(key: string, value: unknown): Promise<void> {
    if (!this._wda) {
      return;
    }
    return await this.wda.proxy.command('/appium/settings', 'POST', {
      settings: {[key]: value},
    });
  }

  // eslint-disable-next-line @typescript-eslint/no-unused-vars
  override proxyActive(sessionId: string): boolean {
    return this.isProxyActive;
  }

  // eslint-disable-next-line @typescript-eslint/no-unused-vars
  override getProxyAvoidList(sessionId: string): RouteMatcher[] {
    return this.chromedriver ? WEBVIEW_NO_PROXY : NO_PROXY;
  }

  override canProxy(): boolean {
    return true;
  }

  async proxyCommand(url: string, method: HTTPMethod, body: HTTPBody = null): Promise<any> {
    if (this.chromedriver) {
      return await this.chromedriver.jwproxy.command(url, method, body);
    }
    return await this.wda.proxy.command(url, method, body);
  }

  // Timeouts belong to the session: keep them here and mirror to Chromedriver in a web view
  override async timeouts(
    type?: string,
    ms?: number | string,
    script?: TimeoutValue,
    pageLoad?: TimeoutValue,
    implicit?: TimeoutValue,
    command?: number,
  ): Promise<void> {
    if (type && ms !== undefined) {
      // The deprecated 'type'/'ms' form is validated by the base driver; only map it for mirroring
      const legacyMs = this.parseTimeoutArgument(ms);
      script = type === 'script' ? legacyMs : undefined;
      pageLoad = type === 'page load' ? legacyMs : undefined;
      implicit = type === 'implicit' ? legacyMs : undefined;
    }
    if (pageLoad !== undefined && !this.chromedriver) {
      throw new errors.NotImplementedError('Not implemented: page load timeout is only supported in web view contexts');
    }
    await super.timeouts(type, ms, script, pageLoad, implicit, command);
    for (const [name, value] of Object.entries({script, pageLoad, implicit})) {
      if (value !== undefined) {
        await this.chromedriver?.jwproxy.command('/timeouts', 'POST', {[name]: value});
      }
    }
  }

  isWebviewEnabled(): boolean {
    return !!this.opts?.webviewEnabled;
  }

  assertWebviewEnabled(): void {
    if (!this.isWebviewEnabled()) {
      throw new errors.InvalidArgumentError(`Web view support must be enabled with the 'webviewEnabled' capability`);
    }
  }

  /**
   * Stops Chromedriver, if any, and routes the commands back to WebDriverAgentMac.
   * Also waits (bounded) for in-flight context switches and background Chromedriver stops.
   */
  async stopChromedriver(): Promise<void> {
    this._beginContextSwitch();
    const cd = this.chromedriver;
    this.resetWebviewState();
    await this.stopChromedriverQuietly(cd);
    if (this._inFlightContextSwitches.size > 0) {
      let timer: NodeJS.Timeout | undefined;
      try {
        await Promise.race([
          Promise.all(this._inFlightContextSwitches),
          new Promise<void>((resolve) => {
            timer = setTimeout(resolve, 5000);
          }),
        ]);
      } finally {
        clearTimeout(timer);
      }
    }
    while (this._stoppingChromedrivers.size > 0) {
      await Promise.all(this._stoppingChromedrivers);
    }
  }

  /** @internal Throws if session teardown has begun */
  _assertNotDeleting(): void {
    if (this._isDeletingSession) {
      throw new errors.NoSuchDriverError('Session has been terminated');
    }
  }

  /** @internal Tracks an in-flight context switch so teardown can wait for it to clean up */
  _trackContextSwitch<T>(work: Promise<T>): Promise<T> {
    let tracked!: Promise<void>;
    tracked = (async () => {
      try {
        await work;
      } catch {
        // Callers receive the original rejection from `work`
      } finally {
        this._inFlightContextSwitches.delete(tracked);
      }
    })();
    this._inFlightContextSwitches.add(tracked);
    return work;
  }

  /** @internal Begins a context switch and returns its generation token */
  _beginContextSwitch(): number {
    return ++this._contextSwitchGeneration;
  }

  /** @internal Reports whether a context switch is still current or was superseded/terminated */
  _getContextSwitchState(generation: number): 'current' | 'superseded' | 'deleting' {
    if (this._isDeletingSession) {
      return 'deleting';
    }
    return generation === this._contextSwitchGeneration ? 'current' : 'superseded';
  }

  /** @internal Stops a superseded Chromedriver in the background while tracking it for teardown */
  _trackChromedriverStop(cd: Chromedriver | null): Promise<void> {
    if (!cd) {
      return Promise.resolve();
    }
    let stop!: Promise<void>;
    stop = (async () => {
      try {
        await this.stopChromedriverQuietly(cd);
      } finally {
        this._stoppingChromedrivers.delete(stop);
      }
    })();
    this._stoppingChromedrivers.add(stop);
    return stop;
  }

  /** @internal Creates a Chromedriver; a seam for unit tests */
  _createChromedriver(opts: ChromedriverOpts): Chromedriver {
    return new Chromedriver(opts);
  }

  /** @internal The executable resolved earlier for the browser, if any */
  _getCachedChromedriverExecutable(browser?: string): string | undefined {
    return browser && this._foundChromedriver?.browser === browser ? this._foundChromedriver.executable : undefined;
  }

  /** @internal Forgets the cached executable, for instance because it does not start any more */
  _forgetCachedChromedriverExecutable(): void {
    this._foundChromedriver = null;
  }

  /**
   * @internal Makes the running Chromedriver the one that serves the context. The previous one is stopped in the
   * background, as the new context is usable already.
   *
   * @param cd - The Chromedriver that is running and switched to the page of the context
   * @param context - The name of the context
   * @param browser - The browser the Chromedriver is for. Its executable is cached unless the user supplied one.
   */
  _replaceChromedriver(cd: Chromedriver, context: string, browser?: string): void {
    if (browser && cd.chromedriver && !this.opts.chromedriverExecutable) {
      this._foundChromedriver = {browser, executable: cd.chromedriver};
    }
    const previous = this.chromedriver;
    this.chromedriver = cd;
    this._currentContext = context;
    void this._trackChromedriverStop(previous);
  }

  private async stopChromedriverQuietly(cd: Chromedriver | null): Promise<void> {
    try {
      await cd?.stop();
    } catch (e: any) {
      log.warn(`Chromedriver cannot be stopped: ${e.message}`);
    }
  }

  resetWebviewState(): void {
    this.chromedriver = null;
    this._currentContext = null;
  }

  override async getStatus(): Promise<any> {
    if (!this._wda) {
      throw new Error('WDA server is not initialized');
    }
    return await this._wda.proxy.command('/status', 'GET');
  }

  // needed to make image plugin work
  async getWindowRect(): Promise<any> {
    return await this.wda.proxy.command('/window/rect', 'GET');
  }

  override validateDesiredCaps(caps: any): caps is Mac2DriverCaps {
    if (!super.validateDesiredCaps(caps)) {
      return false;
    }
    validateSessionCapabilities(caps as Mac2DriverCaps);
    return true;
  }

  override async createSession(
    w3cCapabilities: W3CMac2DriverCaps,
  ): Promise<DefaultCreateSessionResult<Mac2Constraints>> {
    // Start from the defaults, as the new WDA session does
    this.initSettings();
    const [sessionId, caps] = await super.createSession(w3cCapabilities);
    this._wda = WDA_MAC_SERVER;
    this.caps = caps as Mac2DriverCaps;
    // oxlint-disable-next-line no-self-assign -- narrows this.opts' type for the rest of the method
    this.opts = this.opts as Mac2DriverOpts;
    // The host supports a single session: the previous one has to quit first
    await sessionClaimHandler.runExclusive(async () => {
      // The session might have been deleted while it was waiting for its turn
      if (!this._wda || !this.sessionId) {
        throw new errors.NoSuchDriverError('The session has been deleted before it could start');
      }
      this._isDeletingSession = false;
      try {
        await sessionClaimHandler.registerActiveSession(this);
        await sessionClaimHandler.claimHost(this);
        this._hasClaimedHost = true;
        const prerun = caps.prerun as AppleScriptCapability | undefined;
        if (prerun) {
          log.info('Executing prerun AppleScript');
          const output = await this.macosExecAppleScript(prerun.script, undefined, prerun.command);
          if (output.trim()) {
            log.info(`Prerun script output: ${output}`);
          }
        }
        const launch = await prepareWebviewLaunch(caps);
        this._webviewDevtoolsPort = launch.port;
        this._wdaSessionId = await this.wda.startSession(launch.caps, {
          reqBasePath: this.basePath,
        });
      } catch (e: any) {
        await this.deleteSession();
        throw e;
      }
    });
    this.proxyReqRes = (...args: any[]) =>
      this.chromedriver
        ? (this.chromedriver.proxyReq as (...a: any[]) => any).apply(this.chromedriver, args)
        : (this.wda.proxy.proxyReqRes as (...a: any[]) => any).apply(this.wda.proxy, args);
    this.isProxyActive = true;
    return [sessionId, caps];
  }

  override async deleteSession(): Promise<void> {
    sessionClaimHandler.unregisterActiveSession(this);
    // A new session waits for the teardown to complete before it starts
    await sessionClaimHandler.trackTeardown(async () => await this.teardownSession());
  }

  private async teardownSession(): Promise<void> {
    this._isDeletingSession = true;
    await this.stopChromedriver();
    this._foundChromedriver = null;
    await this._screenRecorder?.stop(true);
    if (this._videoChunksBroadcaster.hasPublishers) {
      if (this._wda?.isSessionActive(this._wdaSessionId)) {
        try {
          await this.wda.proxy.command('/wda/video/stop', 'POST', {});
        } catch {}
      }
      await this._videoChunksBroadcaster.shutdown(5000);
    }
    if (this._wda) {
      await this._wda.stopSession(this._wdaSessionId);
    }

    // Skip postrun if the host was never acquired, as the previous session might still be using it
    const postrun = this._hasClaimedHost ? (this.opts.postrun as AppleScriptCapability | undefined) : undefined;
    if (postrun) {
      if (!isAppleScriptCapability(postrun)) {
        log.error(`'postrun' capability value must either contain 'script' or 'command' entry of string type`);
      } else {
        log.info('Executing postrun AppleScript');
        try {
          const output = await this.macosExecAppleScript(postrun.script, undefined, postrun.command);
          if (output.trim()) {
            log.info(`Postrun script output: ${output}`);
          }
        } catch (e: any) {
          log.error(e.message);
        }
      }
    }

    this.resetState();

    await super.deleteSession();
  }

  private initSettings(): void {
    this.settings = new DeviceSettings({elementsCacheOverflowPolicy: 'truncate'}, this.onSettingsUpdate.bind(this));
  }

  private resetState(): void {
    this._wda = null;
    this._wdaSessionId = null;
    this._hasClaimedHost = false;
    this.isProxyActive = false;
    this.resetWebviewState();
    this._webviewDevtoolsPort = null;
    this._videoChunksBroadcaster = new NativeVideoChunksBroadcaster(this.eventEmitter, this.log);
    this._screenRecorder = null;
  }
}

Object.assign(Mac2Driver.prototype, {
  // app-management
  macosLaunchApp,
  macosActivateApp,
  macosTerminateApp,
  macosQueryAppState,
  // applescript
  macosExecAppleScript,
  // execute
  execute,
  // context
  getCurrentContext,
  getContexts,
  setContext,
  getWebViewDetails,
  macosGetContexts,
  // find
  findElOrEls,
  // gestures
  macosSetValue,
  macosClick,
  macosScroll,
  macosSwipe,
  macosRightClick,
  macosHover,
  macosDoubleClick,
  macosClickAndDrag,
  macosClickAndDragAndHold,
  macosKeys,
  macosPressAndHold,
  macosTap,
  macosDoubleTap,
  macosPressAndDrag,
  macosPressAndDragAndHold,
  // clipboard
  macosGetClipboard,
  macosSetClipboard,
  // audit
  macosPerformAccessibilityAudit,
  // navigation
  macosDeepLink,
  // record-screen
  startRecordingScreen,
  stopRecordingScreen,
  macosStartRecordingScreen,
  macosStopRecordingScreen,
  // native-record-screen
  macosStartNativeScreenRecording,
  macosGetNativeScreenRecordingInfo,
  macosStopNativeScreenRecording,
  macosListDisplays,
  // screenshots
  macosScreenshots,
  // source
  macosSource,
  // windows
  getWindowHandle,
  getWindowHandles,
  macosListWindows,
  macosAdjustWindow,
});
