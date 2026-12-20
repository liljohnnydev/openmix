import test from 'node:test';
import assert from 'node:assert/strict';
import { createCommandQueue } from '../src/command-queue.js';
const turn = () => new Promise(resolve => setImmediate(resolve));

test('coalesces slider changes without dropping a pending mute', async () => {
  const calls = [];
  const queue = createCommandQueue(async (...args) => calls.push(args));
  queue.schedule('master', 'set_master_audio', {volume: 0.2, muted: null});
  queue.schedule('master', 'set_master_audio', {volume: null, muted: true});
  queue.schedule('master', 'set_master_audio', {volume: 0.7, muted: null});
  assert.equal(queue.busy, true);
  await turn();
  assert.deepEqual(calls, [['set_master_audio', {volume: 0.7, muted: true}]]);
  assert.equal(queue.busy, false);
});

test('serializes in-flight writes and sends the most recent pending value', async () => {
  const calls = [];
  let finish;
  const queue = createCommandQueue((command, data) => {
    calls.push(data);
    return new Promise(resolve => { finish = resolve; });
  });
  queue.schedule('app', 'write', {volume: 0.1});
  await turn();
  queue.schedule('app', 'write', {volume: 0.4});
  queue.schedule('app', 'write', {volume: 0.9});
  assert.equal(calls.length, 1);
  finish();
  await turn();
  assert.deepEqual(calls, [{volume: 0.1}, {volume: 0.9}]);
  finish();
  await turn();
  assert.equal(queue.busy, false);
  assert.equal(queue.revision, 3);
});

test('reports failures and permits a retry', async () => {
  const errors = [];
  let fail = true;
  const queue = createCommandQueue(async () => {
    if (fail) throw new Error('device disconnected');
  }, error => errors.push(error.message));
  queue.schedule('mic', 'write', {muted: true});
  await turn();
  assert.deepEqual(errors, ['device disconnected']);
  fail = false;
  queue.schedule('mic', 'write', {muted: false});
  await turn();
  assert.equal(queue.busy, false);
  assert.equal(errors.length, 1);
});
