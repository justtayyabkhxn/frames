// Network access: phones and other devices on the same Wi-Fi reach Frames with the pairing code
// from the QR code (header x-api-key, Bearer token, or the cookie set by /pair). This PC needs none.
import { randomInt, timingSafeEqual } from 'node:crypto';
import os from 'node:os';

// Networks only this PC sees (WSL, virtual machines, containers)
const INTERNAL = /WSL|Default Switch|VirtualBox|VMware|Docker|Loopback|vboxnet|veth(?!ernet)|docker|br-/i;
// Hyper-V switches; an external one carries the PC's own network address
const HYPERV = /vEthernet|Hyper-V/i;
const PRIVATE = /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/;

/** This PC's IPv4 addresses other devices can reach, likeliest (private LAN) first. */
export function lanAddresses(ifaces = os.networkInterfaces()) {
  const pick = (skip) =>
    Object.entries(ifaces)
      .filter(([name]) => !skip(name))
      .flatMap(([, list]) =>
        list.filter((a) => a.family === 'IPv4' && !a.internal && !a.address.startsWith('169.254.')),
      )
      .map((a) => a.address)
      .sort((a, b) => PRIVATE.test(b) - PRIVATE.test(a));
  const found = pick((name) => INTERNAL.test(name) || HYPERV.test(name));
  return found.length ? found : pick((name) => INTERNAL.test(name));
}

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

/** Host headers this PC's browsers send (a default port 80 is left out). */
export const localHosts = (port) =>
  new Set(['localhost', '127.0.0.1', '[::1]'].flatMap((h) => (port === 80 ? [h, `${h}:80`] : [`${h}:${port}`])));

export const SAFE = new Set(['GET', 'HEAD', 'OPTIONS', 'PROPFIND']);
/** Why Frames turns a request away, as [status, message], or null. */
export function refuse(req, key, token, hosts) {
  const h = req.headers;
  // Other devices need the pairing code; this PC only answers to localhost names (blocks DNS rebinding)
  if (!isLoopback(req.socket.remoteAddress)) {
    if (!sameKey(keyOf(req), key)) return [401, 'Not paired: scan the QR code Frames shows on your PC'];
  } else if (!hosts.has(h.host)) return [403, 'Forbidden host'];
  // Pages of other sites may link to Frames, but not load or frame anything from it (a GET can still make work)
  const site = h['sec-fetch-site'];
  if ((site === 'cross-site' || site === 'same-site') && h['sec-fetch-dest'] !== 'document')
    return [403, 'Cross-site request blocked'];
  // State changes need this origin, the page's token or the pairing code in a header. Browsers send no
  // Sec-Fetch-Site over plain http to a LAN address, but always the Origin.
  const sameOrigin =
    site === 'same-origin' ||
    h.origin === `http://${h.host}` ||
    h.requesttoken === token ||
    sameKey(h['x-api-key'], key);
  return SAFE.has(req.method) || sameOrigin ? null : [403, 'Cross-site request blocked'];
}

/** A fixed word for a device's User-Agent, never the raw text: it ends up in the console. */
export const deviceName = (ua = '') =>
  /^Dart\//.test(ua)
    ? 'Frames app'
    : (['iPhone', 'iPad', 'Android', 'Windows', 'Mac', 'Linux'].find((w) => ua.includes(w)) ?? 'device');
