const test = require('node:test');
const assert = require('node:assert');

test('adds', () => assert.strictEqual(require('./index')(1, 2), 3));
