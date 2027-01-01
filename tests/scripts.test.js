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
  const bridge = load('bridge', { href: 'https://accounts.google.com/' });
  bridge.play(video());
  assert.equal(bridge.messages.length + messages.length, 0);
});

test('jumps to the end of an ad that gets through', () => {
  const { play } = load('adblock');
  const ad = video({ closest: () => ({ querySelector: () => null }) });
  play(ad);
  assert.equal(ad.currentTime, 100);
});

test('reports watch-time requests', () => {
  const { context, messages } = load('bridge');
  context.observed({ getEntries: () => [
    { name: 'https://m.youtube.com/api/stats/watchtime?x=1' }, { name: 'https://m.youtube.com/other' },
  ] });
  assert.deepEqual(messages.map((m) => m.kind), ['history']);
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
  assert.equal((await result).time, 42, 'Even if YouTube starts it over');
  assert.equal(player.time, 42);
});

test('goes on at once with the video it already has', async () => {
  const { silver, player, media } = loadPlayer();
  Object.assign(player, {
    id: 'one',
    getPlayerState: () => 2,
    seekTo(time) { media.currentTime = time; },
    playVideo() { Object.assign(media, { paused: false, readyState: 4 }); },
    loadVideoById() { assert.fail('No need to load it again'); },
  });
  assert.deepEqual({ ...await silver.play('one', true, 90) }, { status: 'playing', time: 90 });
  media.paused = true;
  assert.deepEqual({ ...await silver.play('one', true, 0) }, { status: 'playing', time: 90 });
});

test('goes on where the video was left if YouTube starts it over', async () => {
  const { silver, player, media, start } = loadPlayer();
  const result = silver.play('one', true, 0, 300);
  setTimeout(start, 60);
  assert.deepEqual({ ...await result }, { status: 'playing', time: 300 });
  assert.equal(player.time, undefined, 'YouTube gets to decide first');
  assert.equal(media.currentTime, 300);
});

test("keeps YouTube's own position and the one asked for", async () => {
  for (const [time, place] of [[0, 250], [2, 2]]) {
    const { silver, media, start } = loadPlayer();
    const result = silver.play('one', true, time, 300);
    setTimeout(() => { start(); media.currentTime = place; }, 60);
    assert.equal((await result).time, place);
  }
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

test('turns captions on, translated and off', async () => {
  const { silver, player } = loadPlayer();
  const set = [];
  player.response = { captions: { playerCaptionsTracklistRenderer: {
    captionTracks: [
      { vssId: '.en', languageCode: 'en', name: { simpleText: 'English' } },
      { vssId: 'a.en', languageCode: 'en', kind: 'asr', name: { runs: [{ text: 'English (auto)' }] } },
    ],
    translationLanguages: [{ languageCode: 'fr', languageName: { simpleText: 'French' } }],
  } } };
  player.setOption = (...args) => set.push(args);
  player.getOption = () => [{ vss_id: '.en', languageCode: 'en', own: true }];
  player.getOptions = () => (player.loaded ? ['captions'] : []);
  player.loadModule = () => { player.loaded = true; };

  assert.equal(JSON.stringify(silver.captions()), JSON.stringify({
    tracks: [
      { id: '.en', name: 'English', language: 'en', automatic: false },
      { id: 'a.en', name: 'English (auto)', language: 'en', automatic: true },
    ],
    languages: [{ id: 'fr', name: 'French' }],
  }));
  await silver.setCaptions('', {});
  assert.equal(set.length, 0, 'Nothing to turn off yet');
  assert.equal(await silver.setCaptions('.en', { id: 'fr', name: 'French' }), true);
  assert.equal(set[0][2].own, true);
  assert.equal(set[0][2].translationLanguage.languageCode, 'fr');
  await silver.setCaptions('a.en', {});
  assert.equal(set[1][2].kind, 'asr');
  await silver.setCaptions('', {});
  assert.equal(JSON.stringify(set[2]), '["captions","track",{}]');
  assert.equal(await silver.setCaptions('missing', {}), false);
});

test('tells how often the video was loaded', () => {
  const { document, messages, play } = load('bridge');
  document.querySelector = () => video({ currentTime: 5 });
  play(video());
  document.dispatchEvent(new Event('emptied'));
  play(video());
  assert.deepEqual(messages.map((m) => m.loads), [0, 1]);
});

test('plays on when the system pauses it on leaving, but only then', async () => {
  const { document, run } = load('bridge');
  let plays = 0;
  const media = video({ paused: false, play() { plays++; return Promise.resolve(); } });
  document.querySelector = () => media;
  const pause = () => {
    const event = new Event('pause');
    Object.defineProperty(event, 'target', { value: media });
    document.dispatchEvent(event);
  };
  pause();
  assert.equal(plays, 0);
  run(`__silverControl('stay', 0)`);
  assert.equal(plays, 0, 'It still plays');
  pause();
  assert.equal(plays, 1);
  media.ended = true;
  pause();
  assert.equal(plays, 1);
});
