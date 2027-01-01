import {errors} from 'appium/driver.js';

import type {AppleScriptCapability, Mac2DriverCaps} from './types.js';

/**
 * Runs the session capability checks that the constraints cannot express.
 *
 * @param caps - The selected capabilities, without vendor prefixes
 * @throws {Error} If `prerun` has neither a `script` nor a `command`
 * @throws {errors.InvalidArgumentError} If web views are enabled with `noReset`, but without a debugging port
 */
export function validateSessionCapabilities(caps: Mac2DriverCaps): void {
  if (caps.prerun && !isAppleScriptCapability(caps.prerun)) {
    throw new Error(`'prerun' capability value must either contain 'script' or 'command' entry of string type`);
  }
  // The arguments are ignored if the already running app is just activated
  if (caps.webviewEnabled && caps.noReset && !caps.webviewDevtoolsPort) {
    throw new errors.InvalidArgumentError(
      `'webviewDevtoolsPort' capability must be set along with 'noReset', since the app arguments ` +
        `might be ignored and the debugging port cannot be chosen by the driver`,
    );
  }
}

/** Whether the value provides an AppleScript to run */
export function isAppleScriptCapability(value: object): value is AppleScriptCapability {
  const {script, command} = value as AppleScriptCapability;
  return typeof script === 'string' || typeof command === 'string';
}
