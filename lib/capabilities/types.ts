import type {DriverCaps, DriverOpts, W3CDriverCaps} from '@appium/types';

import type {Mac2Constraints} from './constraints.js';

/** Driver options */
export type Mac2DriverOpts = DriverOpts<Mac2Constraints>;
/** Session capabilities without vendor prefixes */
export type Mac2DriverCaps = DriverCaps<Mac2Constraints>;
/** Capabilities of a W3C session request */
export type W3CMac2DriverCaps = W3CDriverCaps<Mac2Constraints>;

/** The value of the `prerun` and `postrun` capabilities */
export interface AppleScriptCapability {
  command?: string;
  script?: string;
}
