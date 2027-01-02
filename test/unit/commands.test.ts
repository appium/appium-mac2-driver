import assert from 'node:assert/strict';
import {describe, it, mock} from 'node:test';

import {Mac2Driver} from '../../lib/driver.js';

function createDriverWithStubbedWda(impl: (...args: any[]) => Promise<any>) {
  const driver = new Mac2Driver({} as any);
  const command = mock.fn(impl);
  (driver as any)._wda = {
    proxy: {command},
    isSessionActive: () => true,
  };
  return {driver, command};
}

describe('app-management commands', () => {
  it('should forward macosLaunchApp to POST /wda/apps/launch', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => null);

    await driver.macosLaunchApp('com.apple.calculator', '/Applications/Calculator.app', ['-v'], {FOO: '1'});

    assert.equal(command.mock.callCount(), 1);
    assert.deepEqual(command.mock.calls[0].arguments, [
      '/wda/apps/launch',
      'POST',
      {
        arguments: ['-v'],
        environment: {FOO: '1'},
        bundleId: 'com.apple.calculator',
        path: '/Applications/Calculator.app',
      },
    ]);
  });

  it('should forward macosActivateApp to POST /wda/apps/activate', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => null);

    await driver.macosActivateApp('com.apple.finder', '/System/Library/CoreServices/Finder.app');

    assert.equal(command.mock.callCount(), 1);
    assert.deepEqual(command.mock.calls[0].arguments, [
      '/wda/apps/activate',
      'POST',
      {bundleId: 'com.apple.finder', path: '/System/Library/CoreServices/Finder.app'},
    ]);
  });

  it('should forward macosTerminateApp to POST /wda/apps/terminate and return boolean', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => true);

    const terminated = await driver.macosTerminateApp('com.apple.calculator');

    assert.equal(terminated, true);
    assert.equal(command.mock.callCount(), 1);
    assert.deepEqual(command.mock.calls[0].arguments, [
      '/wda/apps/terminate',
      'POST',
      {bundleId: 'com.apple.calculator', path: undefined},
    ]);
  });

  it('should forward macosQueryAppState to POST /wda/apps/state and return state code', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => 4);

    const state = await driver.macosQueryAppState('com.apple.calculator');

    assert.equal(state, 4);
    assert.equal(command.mock.callCount(), 1);
    assert.deepEqual(command.mock.calls[0].arguments, [
      '/wda/apps/state',
      'POST',
      {bundleId: 'com.apple.calculator', path: undefined},
    ]);
  });
});

describe('clipboard commands', () => {
  it('should default contentType to plaintext for macosSetClipboard', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => undefined);

    await driver.macosSetClipboard('aGVsbG8=');

    assert.equal(command.mock.callCount(), 1);
    assert.deepEqual(command.mock.calls[0].arguments, [
      '/wda/setPasteboard',
      'POST',
      {content: 'aGVsbG8=', contentType: 'plaintext'},
    ]);
  });

  it('should pass custom contentType for macosSetClipboard', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => undefined);

    await driver.macosSetClipboard('aHR0cHM6Ly9leGFtcGxlLmNvbQ==', 'url');

    assert.equal(command.mock.callCount(), 1);
    assert.deepEqual(command.mock.calls[0].arguments, [
      '/wda/setPasteboard',
      'POST',
      {content: 'aHR0cHM6Ly9leGFtcGxlLmNvbQ==', contentType: 'url'},
    ]);
  });

  it('should default contentType to plaintext and accept custom type for macosGetClipboard', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => 'aGVsbG8=');

    assert.equal(await driver.macosGetClipboard(), 'aGVsbG8=');
    assert.equal(await driver.macosGetClipboard('image'), 'aGVsbG8=');
    assert.deepEqual(command.mock.calls[0].arguments, ['/wda/getPasteboard', 'POST', {contentType: 'plaintext'}]);
    assert.deepEqual(command.mock.calls[1].arguments, ['/wda/getPasteboard', 'POST', {contentType: 'image'}]);
  });
});

describe('audit command', () => {
  it('should forward macosPerformAccessibilityAudit with and without auditTypes', async () => {
    const findings = [
      {
        detailedDescription: 'Missing label',
        compactDescription: 'No label',
        auditType: 'XCUIAccessibilityAuditTypeSufficientElementDescription',
        element: 'el-1',
        elementDescription: 'Button',
      },
    ];
    const {driver, command} = createDriverWithStubbedWda(async () => findings);

    assert.deepEqual(await driver.macosPerformAccessibilityAudit(), findings);
    assert.deepEqual(await driver.macosPerformAccessibilityAudit(['XCUIAccessibilityAuditTypeContrast']), findings);
    assert.deepEqual(command.mock.calls[0].arguments, [
      '/wda/performAccessibilityAudit',
      'POST',
      {auditTypes: undefined},
    ]);
    assert.deepEqual(command.mock.calls[1].arguments, [
      '/wda/performAccessibilityAudit',
      'POST',
      {auditTypes: ['XCUIAccessibilityAuditTypeContrast']},
    ]);
  });
});

describe('navigation command', () => {
  it('should forward macosDeepLink with and without bundleId', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => null);

    await driver.macosDeepLink('https://example.com');
    await driver.macosDeepLink('myapp://open', 'com.example.app');

    assert.deepEqual(command.mock.calls[0].arguments, [
      '/url',
      'POST',
      {url: 'https://example.com', bundleId: undefined},
    ]);
    assert.deepEqual(command.mock.calls[1].arguments, [
      '/url',
      'POST',
      {url: 'myapp://open', bundleId: 'com.example.app'},
    ]);
  });
});

describe('screenshots command', () => {
  it('should forward macosScreenshots with and without displayId', async () => {
    const screenshots = {1: {id: 1, payload: 'abc', isMain: true}};
    const {driver, command} = createDriverWithStubbedWda(async () => screenshots);

    assert.deepEqual(await driver.macosScreenshots(), screenshots);
    assert.deepEqual(await driver.macosScreenshots(2), screenshots);
    assert.deepEqual(command.mock.calls[0].arguments, ['/wda/screenshots', 'POST', {displayId: undefined}]);
    assert.deepEqual(command.mock.calls[1].arguments, ['/wda/screenshots', 'POST', {displayId: 2}]);
  });
});

describe('source command', () => {
  it('should request xml format by default and encode custom formats', async () => {
    const {driver, command} = createDriverWithStubbedWda(async () => '<App/>');

    assert.equal(await driver.macosSource(), '<App/>');
    assert.equal(await driver.macosSource('debug description'), '<App/>');
    assert.deepEqual(command.mock.calls[0].arguments, ['/source?format=xml', 'GET']);
    assert.deepEqual(command.mock.calls[1].arguments, ['/source?format=debug%20description', 'GET']);
  });
});

describe('WDA proxy error propagation', () => {
  it('should propagate errors returned by wda.proxy.command', async () => {
    const proxyError = new Error('wda error');
    const {driver} = createDriverWithStubbedWda(async () => {
      throw proxyError;
    });

    await assert.rejects(() => driver.macosSource(), proxyError);
  });
});
