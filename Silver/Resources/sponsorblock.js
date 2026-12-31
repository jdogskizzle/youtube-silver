// Runs in an isolated world: shares the page's DOM but not its JavaScript.
(() => {
  'use strict';
  if (!/(^|\.)youtube\.com$/.test(location.hostname)) return;

  const post = (message) => window.webkit.messageHandlers.silver.postMessage(message);
  const report = (kind, detail = '') => post({ type: 'event', kind, detail }).catch(() => {});

  let loadedID = null;
  let segments = [];

  function currentVideoID() {
    // Set by player.js, because the warm player never changes the address.
    const playing = document.documentElement.dataset.silverVideo;
    if (playing) return playing;
    const url = new URL(location.href);
    if (url.pathname === '/watch') return url.searchParams.get('v');
    return url.pathname.match(/^\/shorts\/([\w-]+)/)?.[1] ?? null;
  }

  async function load(id) {
    loadedID = id;
    segments = [];
    if (!id) return;
    try {
      const found = await post({ type: 'segments', videoID: id });
      // The viewer may have moved to another video while this was loading.
      if (loadedID === id) segments = found.map((s) => ({ ...s, skipped: false }));
    } catch {
      // The app has already logged the error.
    }
  }

  // YouTube changes videos without reloading the page, so check as it plays.
  document.addEventListener('timeupdate', (event) => {
    const video = event.target;
    const id = currentVideoID();
    if (id !== loadedID) load(id);
    if (video.closest?.('.ad-showing')) return;

    const now = video.currentTime;
    const segment = segments.find((s) => !s.skipped && now >= s.start && now < s.end - 0.25);
    if (!segment) return;
    // Skip once only, so rewinding lets you watch the segment.
    segment.skipped = true;
    video.currentTime = Math.min(segment.end, video.duration || segment.end);
    report('segment-skipped', segment.category);
  }, true);

  for (const kind of ['ad-stripped', 'ad-fallback']) {
    document.addEventListener(`silver:${kind}`, () => report(kind));
  }

  // Notes when YouTube's player reports watch time, which feeds history.
  new PerformanceObserver((list) => {
    for (const entry of list.getEntries()) {
      if (entry.name.includes('/api/stats/watchtime')) report('history');
    }
  }).observe({ type: 'resource', buffered: true });
})();
