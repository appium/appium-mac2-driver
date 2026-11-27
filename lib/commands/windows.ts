import {errors} from 'appium/driver.js';

import type {Mac2Driver} from '../driver.js';
import type {AdjustedWindowInfo, WindowInfo, WindowState} from '../types.js';

declare module '../driver.js' {
  interface Mac2Driver {
    getWindowHandle(...args: Parameters<typeof getWindowHandle>): ReturnType<typeof getWindowHandle>;
    getWindowHandles(...args: Parameters<typeof getWindowHandles>): ReturnType<typeof getWindowHandles>;
    macosListWindows(...args: Parameters<typeof macosListWindows>): ReturnType<typeof macosListWindows>;
    macosAdjustWindow(...args: Parameters<typeof macosAdjustWindow>): ReturnType<typeof macosAdjustWindow>;
  }
}

function extractValidWindows(windows: readonly WindowInfo[]): WindowInfo[] {
  if (!Array.isArray(windows)) {
    return [];
  }
  const seen = new Set<string>();
  const valid: WindowInfo[] = [];
  for (const win of windows) {
    if (typeof win?.windowId === 'string' && win.windowId.length > 0 && !seen.has(win.windowId)) {
      seen.add(win.windowId);
      valid.push(win);
    }
  }
  return valid;
}

function selectActiveWindow(windows: WindowInfo[]): WindowInfo | undefined {
  return windows.find((w) => w.isMain === true) ?? windows.find((w) => w.isFocused === true) ?? windows[0];
}

/**
 * Returns the handle of the active window of the current application.
 *
 * Selects the main window first, falling back to the focused window and then
 * the first available window, matching WDA's `mainWindowOfApplication:` logic.
 *
 * @returns The window identifier of the active window
 * @throws {errors.NoSuchWindowError} If the current application has no open windows
 */
export async function getWindowHandle(this: Mac2Driver): Promise<string> {
  if (this.chromedriver) {
    return (await this.chromedriver.jwproxy.command('/window', 'GET')) as string;
  }
  const windows = extractValidWindows(await this.macosListWindows());
  const activeWindow = selectActiveWindow(windows);
  if (!activeWindow) {
    throw new errors.NoSuchWindowError('The current application has no open windows');
  }
  return activeWindow.windowId;
}

/**
 * Returns the handles of all open windows of the current application.
 *
 * @returns A list of unique window identifiers
 */
export async function getWindowHandles(this: Mac2Driver): Promise<string[]> {
  if (this.chromedriver) {
    return (await this.chromedriver.jwproxy.command('/window/handles', 'GET')) as string[];
  }
  const windows = extractValidWindows(await this.macosListWindows());
  return windows.map((w) => w.windowId);
}

/**
 * Lists the windows of the current application
 *
 * @returns Information about each window, including its element identifier
 */
export async function macosListWindows(this: Mac2Driver): Promise<WindowInfo[]> {
  return (await this.wda.proxy.command('/wda/windows', 'GET')) as WindowInfo[];
}

/**
 * Changes the state and/or geometry of an application window, optionally moving it to another display
 *
 * @param windowId - Identifier of the window element. The main window is used by default
 * @param state - The state to put the window into
 * @param x - Horizontal origin. Global, or relative to the display if `displayId` is set
 * @param y - Vertical origin. Global, or relative to the display if `displayId` is set
 * @param width - Window width
 * @param height - Window height
 * @param displayId - Identifier of the display to move the window to
 * @returns The updated window information. `windowId` is null if a minimized window was adjusted
 */
export async function macosAdjustWindow(
  this: Mac2Driver,
  windowId?: string,
  state?: WindowState,
  x?: number,
  y?: number,
  width?: number,
  height?: number,
  displayId?: number,
): Promise<AdjustedWindowInfo> {
  return (await this.wda.proxy.command('/wda/window/adjust', 'POST', {
    windowId,
    state,
    x,
    y,
    width,
    height,
    displayId,
  })) as AdjustedWindowInfo;
}
