import https from 'node:https';

// Provizorní propojení Vercel → existující PHP rezervace na Webglobe.
// Stále jen jediný primární zdroj dat, žádná lokální kopie ani nová databáze.
// Provozní DNS patří dlouhodobě přesměrovat přímo na Webglobe.
const WEBGLOBE_IP = '62.109.150.73';
const WEBGLOBE_HOST = 'www.chatahlinenka.cz';
const MAX_BODY_BYTES = 1_500_000;
const MAX_RESPONSE_BYTES = 12_000_000;
const COPY_RESPONSE_HEADERS = [
  'content-type', 'content-disposition', 'set-cookie', 'cache-control',
  'x-content-type-options', 'referrer-policy',
];

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store, max-age=0');
  if (req.method !== 'GET' && req.method !== 'POST') {
    res.status(405).json({ ok: false, message: 'Nepodporovaná metoda.' });
    return;
  }
  let requestUrl;
  try {
    requestUrl = new URL(req.url, 'https://' + WEBGLOBE_HOST);
  } catch {
    res.status(400).json({ ok: false, message: 'Neplatná adresa.' });
    return;
  }
  const route = '/api/rezervace.php' + requestUrl.search;
  const inputParts = [];
  let inputBytes = 0;
  try {
    if (req.method === 'POST') {
      // U Node.js funkce Vercelu může být tělo už předem parsované.
      if (req.body !== undefined) {
        const input = typeof req.body === 'string'
          ? Buffer.from(req.body, 'utf8')
          : Buffer.isBuffer(req.body)
            ? req.body
            : Buffer.from(JSON.stringify(req.body), 'utf8');
        inputBytes = input.length;
        inputParts.push(input);
      } else {
        for await (const chunk of req) {
          inputBytes += chunk.length;
          if (inputBytes > MAX_BODY_BYTES) break;
          inputParts.push(chunk);
        }
      }
      if (inputBytes > MAX_BODY_BYTES) {
        res.status(413).json({ ok: false, message: 'Požadavek je příliš velký.' });
        return;
      }
    }
    const input = Buffer.concat(inputParts);
    const headers = {
      host: WEBGLOBE_HOST,
      accept: req.headers.accept || '*/*',
      'user-agent': 'Hlinenka-Vercel-Proxy/1.0',
      'content-length': String(input.length),
    };
    if (req.headers.cookie) headers.cookie = req.headers.cookie;
    if (req.headers['content-type']) headers['content-type'] = req.headers['content-type'];
    if (req.headers.origin) headers.origin = req.headers.origin;
    if (req.headers.referer) headers.referer = req.headers.referer;
    const upstream = await new Promise((resolve, reject) => {
      const httpReq = https.request({
        hostname: WEBGLOBE_IP,
        port: 443,
        method: req.method,
        path: route,
        servername: WEBGLOBE_HOST,
        rejectUnauthorized: true,
        headers,
        timeout: 20000,
      }, (upstreamRes) => {
        const parts = [];
        let size = 0;
        upstreamRes.on('data', chunk => {
          size += chunk.length;
          if (size > MAX_RESPONSE_BYTES) {
            upstreamRes.destroy(new Error('Příliš velká odpověď serveru'));
            return;
          }
          parts.push(chunk);
        });
        upstreamRes.on('error', reject);
        upstreamRes.on('end', () => resolve({
          status: upstreamRes.statusCode,
          headers: upstreamRes.headers,
          body: Buffer.concat(parts),
        }));
      });
      httpReq.on('timeout', () => httpReq.destroy(new Error('Vypršel čas spojení')));
      httpReq.on('error', reject);
      httpReq.end(input);
    });
    for (const header of COPY_RESPONSE_HEADERS) {
      if (upstream.headers[header] !== undefined) {
        res.setHeader(header, upstream.headers[header]);
      }
    }
    res.status(upstream.status || 502).send(upstream.body);
  } catch {
    res.status(502).json({
      ok: false,
      message: 'Rezervační server je momentálně nedostupný. Kontaktujte nás prosím e-mailem nebo telefonicky.',
    });
  }
}
