// Runs in an isolated world. Connects the native controls to the video.
(() => {
  'use strict';
  if (location.hostname !== 'm.youtube.com') return;

  const current = () => document.querySelector('video.html5-main-video');

  const report = (kind) => window.webkit.messageHandlers.silver
    .postMessage({ type: 'event', kind, detail: '' }).catch(() => {});
  for (const kind of ['ad-stripped', 'ad-fallback']) {
    document.addEventListener(`silver:${kind}`, () => report(kind));
  }

  // Notes when YouTube's player reports watch time, which feeds history.
  new PerformanceObserver((list) => {
    for (const entry of list.getEntries()) {
      if (entry.name.includes('/api/stats/watchtime')) report('history');
    }
  }).observe({ type: 'resource', buffered: true });

  function send() {
    const video = current();
    if (!video) return;
    window.webkit.messageHandlers.silver.postMessage({
      type: 'state',
      time: video.currentTime,
      // Live streams report an infinite duration, which cannot be sent.
      duration: Number.isFinite(video.duration) ? video.duration : 0,
      paused: video.paused,
      buffering: !video.paused && video.readyState < 3,
      ended: video.ended,
      floating: video.webkitPresentationMode === 'picture-in-picture',
      rate: video.playbackRate,
      // Qualities are named after the shorter side, even for vertical videos.
      height: Math.min(video.videoWidth, video.videoHeight),
    }).catch(() => {});
  }

  for (const event of ['timeupdate', 'play', 'playing', 'pause', 'waiting', 'seeked',
    'ended', 'ratechange', 'durationchange', 'resize',
    'webkitpresentationmodechanged']) {
    document.addEventListener(event, send, true);
  }

  // YouTube restores its own volume with each video. The app's comes first.
  let volume = null;
  document.addEventListener('volumechange', (event) => {
    if (volume !== null && Math.abs(event.target.volume - volume) > 0.01) event.target.volume = volume;
  }, true);

  window.__silverControl = (action, value) => {
    const video = current();
    if (!video) return;
    if (action === 'play') video.play().catch(() => {});
    else if (action === 'pause') video.pause();
    else if (action === 'seek') video.currentTime = value;
    else if (action === 'rate') video.playbackRate = value;
    else if (action === 'volume') video.volume = volume = value;
    else if (action === 'mute') video.muted = value > 0;
    else if (action === 'float') {
      video.disablePictureInPicture = false;
      video.webkitSetPresentationMode?.(value > 0 ? 'picture-in-picture' : 'inline');
    }
  };
})();
