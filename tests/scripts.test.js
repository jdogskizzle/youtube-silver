const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const tick = () => new Promise((resolve) => setImmediate(resolve));

function load(name, { href = 'https://m.youtube.com/watch?v=abc', reply = () => null, globals = {} } = {}) {
  const document = new EventTarget();
  document.documentElement = { append() {}, dataset: {} };
  document.createElement = () => ({});
  const messages = [];
  const context = vm.createContext({
    document, URL, Event, setTimeout, performance, TextEncoder, crypto, ...globals,
    location: new URL(href),
    Response: class { json() { return Promise.resolve({ adSlots: [1], ok: 1 }); } },
    PerformanceObserver: class {
      constructor(cb) { context.observed = cb; }
      observe() {}
    },
    webkit: { messageHandlers: { silver: {
      async postMessage(m) { messages.push(m); return reply(m); },
    } } },
  });
  context.window = context;
  const file = path.join(__dirname, '../Silver/Resources', `${name}.js`);
  vm.runInContext(fs.readFileSync(file, 'utf8'), context);
  const play = (video) => {
    const event = new Event('timeupdate');
    Object.defineProperty(event, 'target', { value: video });
    document.dispatchEvent(event);
  };
  return { context, document, messages, play, run: (code) => vm.runInContext(code, context) };
}

const video = (props) => ({ currentTime: 0, duration: 100, closest: () => null, ...props });

test('strips ads from every route player data arrives by', async () => {
  const { run, document } = load('adblock');
  let reports = 0;
  document.addEventListener('silver:ad-stripped', () => reports++);
  assert.equal(run(`JSON.stringify(JSON.parse('{"adPlacements":[1],"videoDetails":{"a":1}}'))`),
    '{"videoDetails":{"a":1}}');
  assert.equal(run(`JSON.stringify(JSON.parse('[{"playerResponse":{"playerAds":[1],"b":2}}]'))`),
    '[{"playerResponse":{"b":2}}]');
  assert.equal(run(`var ytInitialPlayerResponse = {adSlots:[1],c:3}; JSON.stringify(ytInitialPlayerResponse)`),
    '{"c":3}');
  assert.equal(JSON.stringify(await run('new Response().json()')), '{"ok":1}');
  assert.equal(reports, 4);
});

test('leaves ordinary JSON alone', () => {
  const { run } = load('adblock');
  assert.equal(run(`JSON.stringify([JSON.parse('null'), JSON.parse('[1,null,"x"]'), JSON.parse('{"a":2}', (k, v) => v)])`),
    '[null,[1,null,"x"],{"a":2}]');
});

test('does nothing on Google sign-in pages', () => {
  const { run, messages, play } = load('adblock', { href: 'https://accounts.google.com/' });
  assert.equal(run(`JSON.parse('{"adSlots":1}').adSlots`), 1);
  const sponsor = load('sponsorblock', { href: 'https://accounts.google.com/' });
  sponsor.play(video());
  assert.equal(sponsor.messages.length + messages.length, 0);
});

test('jumps to the end of an ad that gets through', () => {
  const { play } = load('adblock');
  const ad = video({ closest: () => ({ querySelector: () => null }) });
  play(ad);
  assert.equal(ad.currentTime, 100);
});

test('skips a segment once, then allows rewinding into it', async () => {
  const { play, messages } = load('sponsorblock', {
    reply: (m) => (m.type === 'segments' ? [{ id: '1', category: 'sponsor', start: 10, end: 20 }] : null),
  });
  const v = video();
  play(v);
  await tick();
  assert.equal(v.currentTime, 0);
  v.currentTime = 10.1;
  play(v);
  assert.equal(v.currentTime, 20);
  v.currentTime = 12;
  play(v);
  assert.equal(v.currentTime, 12);
  assert.deepEqual(messages.map((m) => m.kind ?? m.type), ['segments', 'segment-skipped']);
});

test('ignores segments that arrive after changing video', async () => {
  const replies = {};
  const { play, context } = load('sponsorblock', {
    reply: (m) => new Promise((resolve) => { replies[m.videoID] = resolve; }),
  });
  const v = video();
  play(v);
  context.location.href = 'https://m.youtube.com/watch?v=next';
  play(v);
  replies.next([]);
  replies.abc([{ id: '1', category: 'sponsor', start: 0, end: 50 }]);
  await tick();
  play(v);
  assert.equal(v.currentTime, 0);
});

test('reports watch-time requests', () => {
  const { context, messages } = load('sponsorblock');
  context.observed({ getEntries: () => [
    { name: 'https://m.youtube.com/api/stats/watchtime?x=1' }, { name: 'https://m.youtube.com/other' },
  ] });
  assert.deepEqual(messages.map((m) => m.kind), ['history']);
});

test('follows the warm player, whose address never changes', async () => {
  const { play, messages, document } = load('sponsorblock', { href: 'https://m.youtube.com/', reply: () => [] });
  document.documentElement.dataset.silverVideo = 'warm';
  play(video());
  await tick();
  assert.equal(messages[0].videoID, 'warm');
});

function loadPlayer({ config = {}, response = {}, cookie = '' } = {}) {
  const requests = [];
  const media = video({ paused: true, readyState: 0, pause() { this.paused = true; } });
  const player = {
    id: null,
    loadVideoById(id, time) { this.id = id; this.time = time; },
    getVideoData() { return { video_id: this.id }; },
    getPlayerResponse: () => player.response,
    response: {},
  };
  const page = load('player', {
    href: 'https://m.youtube.com/',
    globals: {
      ytcfg: { get: (key) => ({ INNERTUBE_CONTEXT: { client: {} }, ...config })[key] },
      fetch: async (url, options) => {
        requests.push({ url, ...options });
        return { ok: true, status: 200, text: async () => '{}', ...response };
      },
    },
  });
  page.document.cookie = cookie;
  page.document.getElementById = () => player;
  page.document.querySelector = () => media;
  const start = () => {
    page.document.dispatchEvent(new Event('emptied'));
    Object.assign(media, { paused: false, readyState: 4, currentTime: 0.1 });
  };
  return { ...page, player, media, requests, start, silver: page.context.window.__silver };
}

test('signs requests only when signed in', async () => {
  const out = loadPlayer({ cookie: 'SAPISID=secret' });
  assert.deepEqual({ ...await out.silver.request('search', { query: 'x' }) }, { signedIn: false, body: '{}' });
  assert.equal(out.requests[0].headers.Authorization, undefined);
  assert.deepEqual(JSON.parse(out.requests[0].body), { context: { client: {} }, query: 'x' });

  const signedIn = loadPlayer({ cookie: 'a=b; SAPISID=secret', config: { LOGGED_IN: true } });
  await signedIn.silver.request('browse', {});
  const [, time, hash] = signedIn.requests[0].headers.Authorization.match(/^SAPISIDHASH (\d+)_(\w+)$/);
  const expected = require('node:crypto').createHash('sha1')
    .update(`${time} secret https://m.youtube.com`).digest('hex');
  assert.equal(hash, expected);
});

test('reports a failed request instead of throwing', async () => {
  const { silver } = loadPlayer({ response: { ok: false, status: 403 } });
  assert.match((await silver.request('browse', {})).error, /403/);
});

test('starts a video in the warm player', async () => {
  const { silver, player, start } = loadPlayer();
  const result = silver.play('one', true);
  setTimeout(start, 60);
  assert.equal((await result).status, 'playing');
  assert.equal(player.id, 'one');
});

test('does not mistake the previous video for the new one', async () => {
  const { silver, media, start } = loadPlayer();
  Object.assign(media, { paused: false, readyState: 4, currentTime: 30 });
  let done = false;
  const result = silver.play('two', true).then((r) => { done = true; return r; });
  await new Promise((resolve) => setTimeout(resolve, 150));
  assert.equal(done, false);
  start();
  assert.equal((await result).status, 'playing');
});

test('gives up on a video when another is chosen', async () => {
  const { silver, start } = loadPlayer();
  const first = silver.play('one', true);
  const second = silver.play('two', true);
  setTimeout(start, 60);
  assert.equal((await first).status, 'superseded');
  assert.equal((await second).status, 'playing');
});

test("passes on YouTube's reason for refusing a video", async () => {
  const { silver, player } = loadPlayer();
  const result = silver.play('one', true);
  setTimeout(() => {
    player.response = { playabilityStatus: { status: 'LOGIN_REQUIRED', reason: 'Sign in' } };
  }, 60);
  assert.deepEqual({ ...await result }, { status: 'error', reason: 'Sign in' });
});

test('closing a video that is still starting keeps it from playing', async () => {
  const { silver, media, document, start } = loadPlayer();
  const result = silver.play('one', true);
  await tick();
  silver.stop();
  start();
  const event = new Event('play');
  Object.defineProperty(event, 'target', { value: media });
  document.dispatchEvent(event);
  assert.equal(media.paused, true);
  assert.equal((await result).status, 'superseded');
});

test('reopens a tab at its own position', async () => {
  const { silver, player, start } = loadPlayer();
  const result = silver.play('one', true, 42);
  setTimeout(start, 60);
  await result;
  assert.equal(player.time, 42);
});

test('lists the qualities that can be played, without duplicates', () => {
  const { silver, player } = loadPlayer();
  player.getAvailableQualityData = () => [
    { quality: 'hd1080', qualityLabel: '1080p Premium', paygatedQualityDetails: {} },
    { quality: 'hd1080', qualityLabel: '1080p60', isPlayable: true },
    { quality: 'hd1080', qualityLabel: '1080p60' },
    { quality: 'hd720', qualityLabel: '720p60', isPlayable: false },
    { quality: 'auto', qualityLabel: 'Auto' },
    { quality: 'large' },
  ];
  assert.equal(JSON.stringify(silver.quality().levels),
    '[{"id":"hd1080","label":"1080p60"},{"id":"large","label":"480p"}]');
  player.getAvailableQualityData = undefined;
  player.getAvailableQualityLevels = () => ['hd720', 'auto'];
  assert.equal(JSON.stringify(silver.quality().levels), '[{"id":"hd720","label":"720p"}]');
});
