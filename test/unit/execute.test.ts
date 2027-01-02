import assert from 'node:assert/strict';
import {afterEach, describe, it, mock} from 'node:test';

import {Mac2Driver} from '../../lib/driver.js';

describe('execute', () => {
  afterEach(() => mock.restoreAll());

  it('should route non-macos scripts to chromedriver when a web view is active', async () => {
    const driver = new Mac2Driver({} as any);
    const command = mock.fn(async () => 42);
    driver.chromedriver = {jwproxy: {command}} as any;

    const result = await driver.execute('return arguments[0] + 1', [41]);
    await driver.execute('return document.title');

    assert.equal(result, 42);
    assert.equal(command.mock.callCount(), 2);
    assert.deepEqual(command.mock.calls[0].arguments, [
      '/execute/sync',
      'POST',
      {script: 'return arguments[0] + 1', args: [41]},
    ]);
    assert.deepEqual(command.mock.calls[1].arguments, [
      '/execute/sync',
      'POST',
      {script: 'return document.title', args: []},
    ]);
  });

  it('should route macos: scripts to executeMethod even when chromedriver is active', async () => {
    const driver = new Mac2Driver({} as any);
    const cdCommand = mock.fn(async () => null);
    driver.chromedriver = {jwproxy: {command: cdCommand}} as any;
    const executeMethod = mock.method(driver, 'executeMethod', async () => 'ok');

    const result = await driver.execute('  macos:   click ', [{x: 1, y: 2}]);

    assert.equal(result, 'ok');
    assert.equal(cdCommand.mock.callCount(), 0);
    assert.equal(executeMethod.mock.callCount(), 1);
    assert.deepEqual(executeMethod.mock.calls[0].arguments, ['macos: click', [{x: 1, y: 2}]]);
  });

  it('should normalize macos: script prefixes', async () => {
    const driver = new Mac2Driver({} as any);
    const executeMethod = mock.method(driver, 'executeMethod', async () => undefined);

    await driver.execute('macos:foo');
    await driver.execute('macos:   foo');
    await driver.execute('  macos: foo  ');

    assert.equal(executeMethod.mock.callCount(), 3);
    assert.deepEqual(executeMethod.mock.calls[0].arguments, ['macos: foo', [{}]]);
    assert.deepEqual(executeMethod.mock.calls[1].arguments, ['macos: foo', [{}]]);
    assert.deepEqual(executeMethod.mock.calls[2].arguments, ['macos: foo', [{}]]);
  });

  it('should preprocess array, object, and undefined arguments', async () => {
    const driver = new Mac2Driver({} as any);
    const executeMethod = mock.method(driver, 'executeMethod', async () => undefined);

    await driver.execute('macos: launchApp', [{bundleId: 'com.apple.finder'}]);
    await driver.execute('macos: launchApp', {bundleId: 'com.apple.safari'});
    await driver.execute('macos: launchApp');

    assert.deepEqual(executeMethod.mock.calls[0].arguments, ['macos: launchApp', [{bundleId: 'com.apple.finder'}]]);
    assert.deepEqual(executeMethod.mock.calls[1].arguments, ['macos: launchApp', [{bundleId: 'com.apple.safari'}]]);
    assert.deepEqual(executeMethod.mock.calls[2].arguments, ['macos: launchApp', [{}]]);
  });
});
