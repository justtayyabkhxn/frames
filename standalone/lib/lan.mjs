// Network access: phones and other devices on the same Wi-Fi reach Frames with the pairing code
// from the QR code (header x-api-key, Bearer token, or the cookie set by /pair). This PC needs none.
import { randomInt, timingSafeEqual } from 'node:crypto';
import os from 'node:os';

const VIRTUAL = /vEthernet|VirtualBox|VMware|WSL|Docker|Hyper-V|Loopback|vboxnet|veth|docker|br-/i;
const PRIVATE = /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/;

/** This PC's IPv4 addresses other devices can reach, likeliest (private LAN) first. */
export const lanAddresses = (ifaces = os.networkInterfaces()) =>
  Object.entries(ifaces)
    .filter(([name]) => !VIRTUAL.test(name))
    .flatMap(([, list]) => list.filter((a) => a.family === 'IPv4' && !a.internal && !a.address.startsWith('169.254.')))
    .map((a) => a.address)
    .sort((a, b) => PRIVATE.test(b) - PRIVATE.test(a));

export const isLoopback = (addr = '') => addr === '::1' || addr.replace(/^::ffff:/, '').startsWith('127.');

// No 0/O/1/I/L: the code is also typed by hand
const ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
export const normalizeKey = (k) => (typeof k === 'string' ? k.toUpperCase().replace(/[^A-Z0-9]/g, '') : '');
export const showKey = (k) => k.match(/.{1,4}/g).join('-');

/** The pairing code, made once and kept in the database so paired phones stay paired. */
export function pairKey(db) {
  let k = db.getKv('pairKey');
  if (!k) db.setKv('pairKey', (k = [...Array(12)].map(() => ALPHABET[randomInt(ALPHABET.length)]).join('')));
  return k;
}

export function keyOf(req) {
  const h = req.headers;
  const bearer = /^Bearer\s+(.+)$/i.exec(h.authorization ?? '')?.[1];
  const cookie = /(?:^|;\s*)frames_key=([^;]+)/.exec(h.cookie ?? '')?.[1];
  return h['x-api-key'] ?? bearer ?? cookie;
}

export const sameKey = (given, key) => {
  const a = Buffer.from(normalizeKey(given));
  const b = Buffer.from(key);
  return a.length === b.length && timingSafeEqual(a, b);
};

export const pairUrl = (ip, port, key) => `http://${ip}:${port}/pair?key=${key}`;
