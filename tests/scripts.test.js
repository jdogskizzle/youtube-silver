const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const tick = () => new Promise((resolve) => setImmediate(resolve));

function load(name, { href = 'https://m.youtube.com/watch?v=abc', reply = () => null } = {}) {
  const document = new EventTarget();
  document.documentElement = { append() {} };
  document.createElement = () => ({});
  const messages = [];
  const context = vm.createContext({
    document, URL, Event,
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
