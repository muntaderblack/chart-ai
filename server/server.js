// Chart AI backend - zero dependencies (Node 18+).
// Receives a chart photo from the app, adds fresh news, asks Claude to analyze, returns JSON.
//
// Env vars:
//   ANTHROPIC_API_KEY   (required)
//   APP_TOKEN           (required) secret the app sends in the x-app-token header
//   ANTHROPIC_MODEL     default: claude-sonnet-5-5
//   ENABLE_WEB_SEARCH   "1" to let Claude run live web searches for news (costs extra)
//   FINNHUB_KEY         optional, adds company/market news from Finnhub
//   ANTHROPIC_BASE_URL  default: https://api.anthropic.com (used by the test mock)
//   PORT                default: 8787

const http = require('http');
const fs = require('fs');
const path = require('path');

const STATIC = {
  '/index.html':           { name: 'index.html',           type: 'text/html; charset=utf-8' },
  '/manifest.webmanifest': { name: 'manifest.webmanifest', type: 'application/manifest+json' },
  '/sw.js':                { name: 'sw.js',                type: 'text/javascript' },
  '/icon-192.png':         { name: 'icon-192.png',         type: 'image/png' },
  '/icon-512.png':         { name: 'icon-512.png',         type: 'image/png' },
};

const PORT = parseInt(process.env.PORT || '8787', 10);
const API_KEY = process.env.ANTHROPIC_API_KEY || '';
const APP_TOKEN = process.env.APP_TOKEN || '';
const MODEL = process.env.ANTHROPIC_MODEL || 'claude-sonnet-5-5';
const BASE_URL = (process.env.ANTHROPIC_BASE_URL || 'https://api.anthropic.com').replace(/\/$/, '');
const WEB_SEARCH = process.env.ENABLE_WEB_SEARCH === '1';
const FINNHUB_KEY = process.env.FINNHUB_KEY || '';

// ---------- News ----------
const FEEDS = [
  { name: 'FXStreet',      url: 'https://www.fxstreet.com/rss/news' },
  { name: 'Investing.com', url: 'https://www.investing.com/rss/news_1.rss' },
  { name: 'MarketWatch',   url: 'https://feeds.content.dowjones.io/public/rss/mw_marketpulse' },
  { name: 'CNBC Markets',  url: 'https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=10000664' },
];

let newsCache = { at: 0, items: [] };

function decode(s) {
  return s
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
    .replace(/<[^>]+>/g, '')
    .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    .trim();
}

function parseRss(xml, source) {
  const items = [];
  const re = /<item[\s>][\s\S]*?<\/item>/g;
  let m;
  while ((m = re.exec(xml)) && items.length < 15) {
    const block = m[0];
    const title = (block.match(/<title>([\s\S]*?)<\/title>/) || [])[1];
    const date = (block.match(/<pubDate>([\s\S]*?)<\/pubDate>/) || [])[1];
    if (title) items.push({ source, title: decode(title), date: date ? decode(date) : '' });
  }
  return items;
}

async function fetchWithTimeout(url, opts = {}, ms = 6000) {
  const ctrl = new AbortController();
  const t = setTimeout(() => ctrl.abort(), ms);
  try { return await fetch(url, { ...opts, signal: ctrl.signal }); }
  finally { clearTimeout(t); }
}

async function getNews() {
  if (Date.now() - newsCache.at < 5 * 60 * 1000 && newsCache.items.length) return newsCache.items;
  const results = await Promise.allSettled(FEEDS.map(async (f) => {
    const r = await fetchWithTimeout(f.url, { headers: { 'user-agent': 'Mozilla/5.0 ChartAI' } });
    if (!r.ok) throw new Error(f.name + ' ' + r.status);
    return parseRss(await r.text(), f.name);
  }));
  let items = results.flatMap((r) => (r.status === 'fulfilled' ? r.value : []));

  if (FINNHUB_KEY) {
    try {
      const r = await fetchWithTimeout(`https://finnhub.io/api/v1/news?category=forex&token=${FINNHUB_KEY}`);
      if (r.ok) {
        const j = await r.json();
        items = items.concat(j.slice(0, 15).map((n) => ({
          source: 'Finnhub', title: n.headline, date: new Date(n.datetime * 1000).toUTCString(),
        })));
      }
    } catch (_) { /* optional source */ }
  }
  newsCache = { at: Date.now(), items };
  return items;
}

const KEYWORDS = {
  gold:   ['gold', 'xau', 'bullion', 'fed', 'dollar', 'yield', 'inflation'],
  oil:    ['oil', 'crude', 'brent', 'wti', 'opec'],
  crypto: ['bitcoin', 'btc', 'crypto', 'ethereum'],
  usd:    ['dollar', 'usd', 'fed', 'fomc', 'nfp', 'cpi', 'payroll', 'yield'],
  eur:    ['euro', 'eur', 'ecb', 'lagarde'],
  gbp:    ['pound', 'gbp', 'sterling', 'boe'],
  jpy:    ['yen', 'jpy', 'boj'],
};

function relevantNews(items, symbol) {
  const s = (symbol || '').toLowerCase();
  const keys = new Set(['fed', 'fomc', 'cpi', 'nfp', 'inflation', 'rate', 'central bank']);
  if (/xau|gold/.test(s)) KEYWORDS.gold.forEach((k) => keys.add(k));
  if (/oil|wti|brent|usoil/.test(s)) KEYWORDS.oil.forEach((k) => keys.add(k));
  if (/btc|eth|crypto/.test(s)) KEYWORDS.crypto.forEach((k) => keys.add(k));
  if (/usd/.test(s)) KEYWORDS.usd.forEach((k) => keys.add(k));
  if (/eur/.test(s)) KEYWORDS.eur.forEach((k) => keys.add(k));
  if (/gbp/.test(s)) KEYWORDS.gbp.forEach((k) => keys.add(k));
  if (/jpy/.test(s)) KEYWORDS.jpy.forEach((k) => keys.add(k));
  // stock tickers / free-text symbols: use the symbol itself as a keyword
  if (s && !/^[a-z]{6}$/.test(s)) keys.add(s);
  const scored = items.map((n) => {
    const t = n.title.toLowerCase();
    let score = 0;
    keys.forEach((k) => { if (t.includes(k)) score++; });
    return { n, score };
  });
  const hits = scored.filter((x) => x.score > 0).sort((a, b) => b.score - a.score).map((x) => x.n);
  return (hits.length ? hits : items).slice(0, 12);
}

// ---------- Claude ----------
const SYSTEM_PROMPT = `You are a careful technical analyst for traders. The user sends a photo or screenshot of a price chart.
Rules:
- Read the symbol, timeframe, candle structure, trend, support/resistance, patterns and indicators that are VISIBLE in the image. Read prices from the price axis. If you cannot read prices or the symbol reliably, say so in "warnings" and set bias to "WAIT".
- Use the news headlines provided only as context for risk. Never invent news, prices or data that you did not see in the image or the headlines. If a headline is not relevant, ignore it.
- Give a concrete plan: bias (BUY / SELL / WAIT), entry (market or limit with price), stop loss, one or two take profits, expected holding style (scalp = minutes, intraday = hours, swing = days), and what would invalidate the idea.
- The stop loss must sit beyond a logical structure level, not an arbitrary distance. Risk:reward should be at least 1:1.5 or you should answer WAIT.
- If the chart is choppy, unclear, or a major news event is imminent, prefer WAIT and explain.
- No guarantees. Confidence is an honest 0-100 estimate of how clean the setup is, not a win probability.
- Write all text fields in Arabic (Iraqi-friendly, simple), keep numbers and symbols in Latin digits.
Return ONLY one JSON object, no markdown, with exactly these keys:
{
 "symbol": string, "timeframe": string,
 "market_regime": "trend_up"|"trend_down"|"range"|"unclear",
 "bias": "BUY"|"SELL"|"WAIT",
 "confidence": number,
 "trade_style": "scalp"|"intraday"|"swing"|"none",
 "entry": { "type": "market"|"limit"|"stop"|"none", "price": number|null },
 "stop_loss": number|null,
 "take_profits": [number],
 "risk_reward": number|null,
 "hold_duration": string,
 "key_levels": { "support": [number], "resistance": [number] },
 "patterns": [string],
 "reasoning": [string],
 "news_impact": string,
 "invalidation": string,
 "warnings": [string]
}`;

function extractJson(text) {
  const start = text.indexOf('{');
  const end = text.lastIndexOf('}');
  if (start < 0 || end < start) throw new Error('model returned no JSON');
  return JSON.parse(text.slice(start, end + 1));
}

async function analyze({ image, mediaType, symbol, timeframe, balance, riskPercent }) {
  const news = relevantNews(await getNews().catch(() => []), symbol);
  const newsText = news.length
    ? news.map((n) => `- [${n.source}] ${n.title}${n.date ? ' (' + n.date + ')' : ''}`).join('\n')
    : '(no headlines available right now)';

  const userText =
    `Now (UTC): ${new Date().toUTCString()}\n` +
    `Symbol hint from user: ${symbol || 'not given - read it from the chart'}\n` +
    `Timeframe hint from user: ${timeframe || 'not given - read it from the chart'}\n` +
    (balance ? `Account balance: ${balance}, risk per trade: ${riskPercent || 1}%\n` : '') +
    `\nLatest market headlines:\n${newsText}\n\nAnalyze the chart image and answer with the JSON object only.`;

  const body = {
    model: MODEL,
    max_tokens: 2000,
    system: SYSTEM_PROMPT,
    messages: [{
      role: 'user',
      content: [
        { type: 'image', source: { type: 'base64', media_type: mediaType || 'image/jpeg', data: image } },
        { type: 'text', text: userText },
      ],
    }],
  };
  if (WEB_SEARCH) body.tools = [{ type: 'web_search_20250305', name: 'web_search', max_uses: 3 }];

  const r = await fetchWithTimeout(`${BASE_URL}/v1/messages`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-api-key': API_KEY, 'anthropic-version': '2023-06-01' },
    body: JSON.stringify(body),
  }, 120000);
  const j = await r.json();
  if (!r.ok) throw new Error('Claude API ' + r.status + ': ' + (j.error && j.error.message || JSON.stringify(j)));
  const text = (j.content || []).filter((b) => b.type === 'text').map((b) => b.text).join('\n');
  const result = extractJson(text);
  result._news = news.slice(0, 6);
  result._model = MODEL;
  return result;
}

// ---------- HTTP ----------
const hits = new Map(); // naive per-IP rate limit: 20 requests / 10 min
function limited(ip) {
  const now = Date.now();
  const arr = (hits.get(ip) || []).filter((t) => now - t < 600000);
  arr.push(now);
  hits.set(ip, arr);
  return arr.length > 20;
}

function send(res, code, obj) {
  const s = JSON.stringify(obj);
  res.writeHead(code, { 'content-type': 'application/json; charset=utf-8', 'access-control-allow-origin': '*' });
  res.end(s);
}

function readBody(req, maxBytes = 12 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    let size = 0; const chunks = [];
    req.on('data', (c) => { size += c.length; if (size > maxBytes) { reject(new Error('too large')); req.destroy(); } else chunks.push(c); });
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', reject);
  });
}

const server = http.createServer(async (req, res) => {
  try {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'content-type,x-app-token', 'access-control-allow-methods': 'GET,POST' });
      return res.end();
    }
    if (req.url === '/health') return send(res, 200, { ok: true, model: MODEL, webSearch: WEB_SEARCH, finnhub: !!FINNHUB_KEY });

    // Static mobile web app (PWA). Whitelisted files only.
    if (req.method === 'GET') {
      const p = req.url.split('?')[0];
      const file = STATIC[p === '/' ? '/index.html' : p];
      if (file) {
        const buf = fs.readFileSync(path.join(__dirname, 'public', file.name));
        res.writeHead(200, { 'content-type': file.type, 'cache-control': 'no-cache' });
        return res.end(buf);
      }
    }

    if (!APP_TOKEN || req.headers['x-app-token'] !== APP_TOKEN) return send(res, 401, { error: 'unauthorized' });
    if (limited(req.socket.remoteAddress)) return send(res, 429, { error: 'too many requests' });

    if (req.method === 'GET' && req.url.startsWith('/news')) {
      const sym = new URL(req.url, 'http://x').searchParams.get('symbol') || '';
      return send(res, 200, { items: relevantNews(await getNews(), sym) });
    }

    if (req.method === 'POST' && req.url === '/analyze') {
      if (!API_KEY) return send(res, 500, { error: 'ANTHROPIC_API_KEY is not set on the server' });
      const data = JSON.parse(await readBody(req));
      if (!data.image) return send(res, 400, { error: 'image (base64) is required' });
      return send(res, 200, await analyze(data));
    }
    send(res, 404, { error: 'not found' });
  } catch (e) {
    console.error(e);
    send(res, 500, { error: String(e.message || e) });
  }
});

server.listen(PORT, () => console.log(`Chart AI server on :${PORT} model=${MODEL} webSearch=${WEB_SEARCH}`));
