import assert from 'node:assert/strict';
import {describe, it} from 'node:test';

import {validateSessionCapabilities} from '../../../lib/capabilities/session.js';
import type {Mac2DriverCaps} from '../../../lib/capabilities/types.js';

describe('validateSessionCapabilities', () => {
  function validate(caps: Record<string, unknown>) {
    validateSessionCapabilities({platformName: 'mac', ...caps} as unknown as Mac2DriverCaps);
  }

  it('accepts a prerun with a script or a command', () => {
    validate({});
    validate({prerun: {script: 'quit app'}});
    validate({prerun: {command: 'beep'}});
  });

  it('rejects a prerun without a script and a command', () => {
    assert.throws(() => validate({prerun: {}}), /'prerun' capability/);
    assert.throws(() => validate({prerun: {script: 1}}), /'prerun' capability/);
  });

  it('requires the debugging port along with noReset in web views', () => {
    assert.throws(() => validate({webviewEnabled: true, noReset: true}), /webviewDevtoolsPort/);
    validate({webviewEnabled: true, noReset: true, webviewDevtoolsPort: 9555});
    validate({noReset: true});
  });
});
