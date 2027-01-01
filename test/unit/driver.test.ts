import assert from 'node:assert/strict';
import {describe, it} from 'node:test';

import {Mac2Driver} from '../../lib/driver.js';

describe('Mac2Driver', () => {
  it('should exist', () => {
    assert.ok(Mac2Driver);
  });

  it('should report the default elementsCacheOverflowPolicy setting', () => {
    const driver = new Mac2Driver({} as any);
    assert.equal(driver.settings.getSettings().elementsCacheOverflowPolicy, 'truncate');
  });

  it('should reject invalid capabilities before a session is created', async () => {
    const driver = new Mac2Driver({} as any);
    const caps = {platformName: 'mac', 'appium:automationName': 'Mac2', 'appium:prerun': {}};
    await assert.rejects(driver.createSession({alwaysMatch: caps, firstMatch: [{}]} as any), /'prerun' capability/);
    assert.equal(driver.sessionId, null);
  });

  describe('postrun', () => {
    function makeDriver(hasClaimedHost: boolean) {
      const driver = new Mac2Driver({} as any);
      const scripts: string[] = [];
      driver.opts = {postrun: {script: 'quit app'}} as any;
      driver.macosExecAppleScript = (async (script: string) => {
        scripts.push(script);
        return '';
      }) as any;
      (driver as any)._hasClaimedHost = hasClaimedHost;
      return {driver, scripts};
    }

    it('runs after a session that has claimed the host', async () => {
      const {driver, scripts} = makeDriver(true);
      await driver.deleteSession();
      assert.deepEqual(scripts, ['quit app']);
    });

    it('is skipped for a session that has failed to claim the host', async () => {
      const {driver, scripts} = makeDriver(false);
      await driver.deleteSession();
      assert.deepEqual(scripts, []);
    });
  });
});
