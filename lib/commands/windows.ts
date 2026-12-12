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

/**
 * Returns the handle of the active window of the current application.
 *
 * HTTP `GET /session/:sessionId/window` requests are proxied directly to WDA
 * (or Chromedriver in a web view context); this method exists for programmatic
 * and plugin callers.
 *
 * Note: WDA window handles are read-only session-scoped UUIDs (`POST /window`
 * and `DELETE /window` are not yet implemented) and are distinct from the
 * element-cache `windowId` values used by `macos: listWindows` and
 * `macos: adjustWindow`.
 *
 * @returns The window handle of the active window
 */
export async function getWindowHandle(this: Mac2Driver): Promise<string> {
  return (await this.proxyCommand('/window', 'GET')) as string;
}

/**
 * Returns the handles of all open windows of the current application.
 *
 * HTTP `GET /session/:sessionId/window/handles` requests are proxied directly to
 * WDA (or Chromedriver in a web view context); this method exists for
 * programmatic and plugin callers.
 *
 * Note: WDA window handles are read-only session-scoped UUIDs (`POST /window`
 * and `DELETE /window` are not yet implemented) and are distinct from the
 * element-cache `windowId` values used by `macos: listWindows` and
 * `macos: adjustWindow`.
 *
 * @returns A list of unique window handles
 */
export async function getWindowHandles(this: Mac2Driver): Promise<string[]> {
  return (await this.proxyCommand('/window/handles', 'GET')) as string[];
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
