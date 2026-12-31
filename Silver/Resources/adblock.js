// Runs in the page's own JavaScript world, before any YouTube code.
(() => {
  'use strict';
  if (!/(^|\.)youtube\.com$/.test(location.hostname)) return;

  const AD_KEYS = ['adPlacements', 'adSlots', 'playerAds', 'adBreakHeartbeatParams'];
  // The isolated script listens for these and passes them to the app.
  const report = (kind) => document.dispatchEvent(new Event(`silver:${kind}`));

  function strip(value) {
    if (!value || typeof value !== 'object') return value;
    let removed = false;
    for (const item of Array.isArray(value) ? value : [value]) {
      for (const target of [item, item?.playerResponse]) {
        if (!target || typeof target !== 'object') continue;
        for (const key of AD_KEYS) {
          if (key in target) {
            delete target[key];
            removed = true;
          }
        }
      }
    }
    if (removed) report('ad-stripped');
    return value;
  }

  const parse = JSON.parse;
  JSON.parse = function (...args) {
    return strip(Reflect.apply(parse, this, args));
  };

  const json = Response.prototype.json;
  Response.prototype.json = function (...args) {
    return Reflect.apply(json, this, args).then(strip);
  };

  // The first video's data can be written straight into the HTML.
  let initial;
  Object.defineProperty(window, 'ytInitialPlayerResponse', {
    configurable: true,
    get: () => initial,
    set: (value) => { initial = strip(value); },
  });

  // Fallback for ads that still get through.
  let lastAd = null;
  document.addEventListener('timeupdate', (event) => {
    const video = event.target;
    const player = video.closest?.('.ad-showing');
    if (!player) {
      lastAd = null;
      return;
    }
    if (lastAd !== video.currentSrc) {
      lastAd = video.currentSrc;
      report('ad-fallback');
    }
    const skip = player.querySelector('.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button');
    if (skip) skip.click();
    else if (Number.isFinite(video.duration)) video.currentTime = video.duration;
  }, true);

  // Feed and companion ads.
  const style = document.createElement('style');
  style.textContent = `
    ad-slot-renderer, ytm-promoted-sparkles-web-renderer,
    ytm-promoted-video-renderer, ytm-companion-ad-renderer,
    ytm-companion-slot { display: none !important; }`;
  const addStyle = () => document.documentElement.append(style);
  if (document.documentElement) addStyle();
  else document.addEventListener('DOMContentLoaded', addStyle);
})();
