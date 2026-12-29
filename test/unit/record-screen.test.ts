import assert from 'node:assert/strict';
import {EventEmitter} from 'node:events';
import path from 'node:path';
import {Writable} from 'node:stream';
import {describe, it} from 'node:test';

import {fs, tempDir} from 'appium/support.js';

import {ScreenRecorder} from '../../lib/commands/record-screen.js';
import {Mac2Driver} from '../../lib/driver.js';

describe('record-screen', () => {
  it('cleans up temporary video file and clears recorder after stop', async () => {
    const tmpRoot = await tempDir.openDir();
    try {
      const videoPath = path.join(tmpRoot, 'recording.mp4');
      await fs.writeFile(videoPath, 'fake-mp4-data');

      const driver = new Mac2Driver({} as any);
      driver._screenRecorder = new ScreenRecorder(videoPath, driver.log, {deviceId: 0});

      const base64 = await driver.macosStopRecordingScreen();
      assert.equal(base64, Buffer.from('fake-mp4-data').toString('base64'));
      assert.equal(driver._screenRecorder, null);
      assert.equal(await fs.exists(videoPath), false);
      assert.equal(await driver.macosStopRecordingScreen(), '');
    } finally {
      await fs.rimraf(tmpRoot);
    }
  });

  it('keeps the recording available for retry if upload fails', async () => {
    const tmpRoot = await tempDir.openDir();
    try {
      const videoPath = path.join(tmpRoot, 'retry.mp4');
      await fs.writeFile(videoPath, 'retry-mp4-data');

      const driver = new Mac2Driver({} as any);
      driver._screenRecorder = new ScreenRecorder(videoPath, driver.log, {deviceId: 0});

      await assert.rejects(driver.macosStopRecordingScreen('invalid://example.invalid/upload'));

      assert.ok(driver._screenRecorder);
      assert.equal(await fs.exists(videoPath), true);

      const base64 = await driver.macosStopRecordingScreen();
      assert.equal(base64, Buffer.from('retry-mp4-data').toString('base64'));
      assert.equal(driver._screenRecorder, null);
      assert.equal(await fs.exists(videoPath), false);
    } finally {
      await fs.rimraf(tmpRoot);
    }
  });

  it('cleans up finished recording before starting a new one', async () => {
    const tmpRoot = await tempDir.openDir();
    try {
      const staleVideoPath = path.join(tmpRoot, 'stale.mp4');
      await fs.writeFile(staleVideoPath, 'stale-data');

      const driver = new Mac2Driver({} as any);
      driver._screenRecorder = new ScreenRecorder(staleVideoPath, driver.log, {deviceId: 0});

      const originalStart = ScreenRecorder.prototype.start;
      ScreenRecorder.prototype.start = async () => {};
      try {
        await driver.macosStartRecordingScreen(0);
      } finally {
        ScreenRecorder.prototype.start = originalStart;
      }

      assert.equal(await fs.exists(staleVideoPath), false);
    } finally {
      await fs.rimraf(tmpRoot);
    }
  });

  it('ignores stdin EPIPE error when stopping ffmpeg', async () => {
    const tmpRoot = await tempDir.openDir();
    try {
      const videoPath = path.join(tmpRoot, 'epipe.mp4');
      await fs.writeFile(videoPath, 'video');

      const driver = new Mac2Driver({} as any);
      const recorder = new ScreenRecorder(videoPath, driver.log, {deviceId: 0});

      const fakeSubProcess = Object.assign(new EventEmitter(), {
        isRunning: true,
        proc: {
          stdin: new Writable({
            write(_chunk, _enc, cb) {
              cb(Object.assign(new Error('write EPIPE'), {code: 'EPIPE'}));
            },
          }),
        },
      });
      (recorder as any)._process = fakeSubProcess;

      const stopPromise = recorder.stop();
      setImmediate(() => fakeSubProcess.emit('exit', 0, null));

      assert.equal(await stopPromise, videoPath);
    } finally {
      await fs.rimraf(tmpRoot);
    }
  });
});
