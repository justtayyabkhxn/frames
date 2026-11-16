// Checks for phone access: QR encoding, LAN addresses, pairing code.
import assert from 'node:assert/strict';
import { isLoopback, keyOf, lanAddresses, normalizeKey, pairKey, sameKey, showKey } from './lib/lan.mjs';
import { qrEncode, qrLines } from './lib/qr.mjs';

// Sizes per version (21 + 4 per version); finder pattern corners are dark
for (const [len, size] of [
  [10, 21],
  [40, 29],
  [60, 33],
  [100, 41],
]) {
  const m = qrEncode('x'.repeat(len));
  assert.equal(m.length, size, `length ${len}`);
  assert.ok(m[0][0] && m[0][size - 1] && m[size - 1][0] && !m[1][1]);
}
assert.throws(() => qrEncode('x'.repeat(300)));
assert.equal(qrLines('http://192.168.1.2:7310/pair?key=ABCD').length, Math.ceil((29 + 4) / 2));

assert.deepEqual(
  lanAddresses({
    'vEthernet (WSL)': [{ family: 'IPv4', address: '172.20.0.1', internal: false }],
    'Loopback Pseudo-Interface 1': [{ family: 'IPv4', address: '127.0.0.1', internal: true }],
    Ethernet: [{ family: 'IPv4', address: '169.254.3.4', internal: false }],
    Tailscale: [{ family: 'IPv4', address: '100.64.1.2', internal: false }],
    'Wi-Fi': [
      { family: 'IPv6', address: 'fe80::1', internal: false },
      { family: 'IPv4', address: '192.168.1.23', internal: false },
    ],
  }),
  ['192.168.1.23', '100.64.1.2'],
);
assert.ok(isLoopback('127.0.0.1') && isLoopback('::1') && isLoopback('::ffff:127.0.0.1'));
assert.ok(!isLoopback('192.168.1.5') && !isLoopback('::ffff:10.0.0.2'));

const kv = new Map();
const db = { getKv: (k) => kv.get(k), setKv: (k, v) => kv.set(k, v) };
const key = pairKey(db);
assert.match(key, /^[A-Z2-9]{12}$/);
assert.equal(pairKey(db), key, 'kept once made');
assert.equal(showKey('ABCDEFGHJKMN'), 'ABCD-EFGH-JKMN');
assert.equal(normalizeKey(' abcd-efgh-jkmn '), 'ABCDEFGHJKMN');
assert.ok(sameKey(showKey(key).toLowerCase(), key));
assert.ok(!sameKey('WRONG', key) && !sameKey(undefined, key) && !sameKey(key.slice(1) + 'A', key));
assert.equal(keyOf({ headers: { 'x-api-key': 'a' } }), 'a');
assert.equal(keyOf({ headers: { authorization: 'Bearer b' } }), 'b');
assert.equal(keyOf({ headers: { cookie: 'x=1; frames_key=c; y=2' } }), 'c');

console.log('lan-test ok');
