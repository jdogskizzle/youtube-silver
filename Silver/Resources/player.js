// Runs in the page's own JavaScript world. Gives the native app two things:
// signed requests for data, and control over which video the player loads.
(() => {
  'use strict';
  if (location.hostname !== 'm.youtube.com') {
    const error = 'YouTube needs a response from you first. Open YouTube from the account menu to continue.';
    window.__silver = {
      request: async () => ({ error }),
      play: async () => ({ status: 'error', reason: error }),
      stop() {},
      quality: () => ({ levels: [] }),
      setQuality() {},
      captions: () => ({ tracks: [], languages: [] }),
      setCaptions: async () => false,
      setCaptionStyle() {},
    };
    return;
  }

  // YouTube pauses when it thinks nobody is looking. The app decides that.
  for (const [name, value] of [['hidden', false], ['visibilityState', 'visible']]) {
    Object.defineProperty(document, name, { configurable: true, get: () => value });
  }
  document.addEventListener('visibilitychange', (event) => event.stopImmediatePropagation(), true);

  const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  const config = (key) => window.ytcfg?.get?.(key);
  const player = () => document.getElementById('movie_player');
  let wanted = null;
  // Nothing may play until the app asks, such as previews on the home page.
  let allowed = location.pathname === '/watch';

  async function until(check, timeout) {
    const deadline = performance.now() + timeout;
    while (!check()) {
      if (performance.now() > deadline) return false;
      await wait(50);
    }
    return true;
  }

  // The same proof of login that YouTube's own scripts attach.
  async function authorization() {
    const secret = document.cookie.match(/(?:^|; )(?:SAPISID|__Secure-3PAPISID)=([^;]+)/)?.[1];
    if (!secret) return null;
    const time = Math.floor(Date.now() / 1000);
    const bytes = new TextEncoder().encode(`${time} ${secret} ${location.origin}`);
    const digest = new Uint8Array(await crypto.subtle.digest('SHA-1', bytes));
    const hex = Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join('');
    return `SAPISIDHASH ${time}_${hex}`;
  }

  async function request(endpoint, body) {
    if (!await until(() => config('INNERTUBE_CONTEXT'), 15000)) {
      return { error: 'YouTube took too long to load.' };
    }
    const headers = {
      'Content-Type': 'application/json',
      'X-Youtube-Client-Name': String(config('INNERTUBE_CONTEXT_CLIENT_NAME')),
      'X-Youtube-Client-Version': String(config('INNERTUBE_CONTEXT_CLIENT_VERSION')),
    };
    if (config('VISITOR_DATA')) headers['X-Goog-Visitor-Id'] = config('VISITOR_DATA');
    const signedIn = Boolean(config('LOGGED_IN'));
    const auth = signedIn && await authorization();
    if (auth) {
      headers.Authorization = auth;
      headers['X-Goog-AuthUser'] = String(config('SESSION_INDEX') ?? 0);
      // Present when a channel other than the account's default is selected.
      if (config('DELEGATED_SESSION_ID')) headers['X-Goog-PageId'] = config('DELEGATED_SESSION_ID');
    }
    try {
      const response = await fetch(`/youtubei/v1/${endpoint}?prettyPrint=false`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ context: config('INNERTUBE_CONTEXT'), ...body }),
      });
      if (!response.ok) return { error: `YouTube returned an error (${response.status}).` };
      return { signedIn, body: await response.text() };
    } catch (error) {
      return { error: String(error.message ?? error) };
    }
  }

  async function play(id, load, time = 0, last = 0) {
    wanted = id;
    allowed = true;
    if (!await until(() => player()?.loadVideoById, load ? 3000 : 15000)) return { status: 'no-player' };
    if (wanted !== id) return { status: 'superseded' };

    const previous = load ? player().getPlayerResponse?.() : null;
    // Loading the video it already has may not restart anything to wait for.
    const isSame = load && player().getVideoData?.()?.video_id === id && player().getPlayerState?.() > 0;
    let restarted = !load || isSame;
    const onRestart = () => { restarted = true; };
    for (const event of ['emptied', 'loadstart']) document.addEventListener(event, onRestart, true);
    if (isSame) {
      if (time > 0) player().seekTo(time, true);
      player().playVideo();
    // Without a position, YouTube applies its own saved one.
    } else if (load) player().loadVideoById(...(time > 0 ? [id, time] : [id]));
    else player().playVideo?.();
    player().unMute?.();

    // YouTube sometimes ignores the position asked for and starts over.
    const began = performance.now();
    let asked = 0;
    let tries = 0;
    const isThere = (video) => {
      const now = performance.now();
      if (!(time > 0) || Math.abs(video.currentTime - time) < 5 + (now - began) / 1000) return true;
      if (!asked) asked = now - 500; // It may be about to get there by itself.
      if (now - asked < 1000) return false;
      if (tries === 3) return true;
      tries += 1;
      asked = now;
      video.currentTime = time;
      return false;
    };
    let result = null;
    await until(() => {
      if (wanted !== id) return (result = { status: 'superseded' });
      const response = player()?.getPlayerResponse?.();
      const verdict = response !== previous && response?.playabilityStatus;
      if (verdict && !['OK', 'LIVE_STREAM_OFFLINE'].includes(verdict.status)) {
        return (result = { status: 'error', reason: verdict.reason ?? verdict.status });
      }
      const video = document.querySelector('video.html5-main-video');
      if (restarted && video && !video.paused && video.currentTime > 0 && video.readyState >= 3
          && !video.closest('.ad-showing') && player().getVideoData?.()?.video_id === id && isThere(video)) {
        return (result = { status: 'playing' });
      }
      return false;
    }, load ? 6000 : 20000);
    for (const event of ['emptied', 'loadstart']) document.removeEventListener(event, onRestart, true);
    if (result?.status !== 'playing') return result ?? { status: 'timeout', detail: condition() };

    const video = document.querySelector('video.html5-main-video');
    if (!(time > 0) && last > 10 && video.currentTime < 5) {
      video.currentTime = last;
      await until(() => wanted !== id || (!video.seeking && video.readyState >= 3), 3000);
      if (wanted !== id) return { status: 'superseded' };
    }
    return { ...result, time: video.currentTime };
  }

  // Why a video did not start, for Diagnostics.
  function condition() {
    const video = document.querySelector('video.html5-main-video');
    if (!video) return 'no video';
    const ahead = Array.from({ length: video.buffered.length }, (_, i) => `${video.buffered.start(i).toFixed(1)}-${video.buffered.end(i).toFixed(1)}`);
    return [
      video.paused ? 'paused' : 'playing', `at ${video.currentTime.toFixed(1)}`, `ready ${video.readyState}`,
      `network ${video.networkState}`, `player ${player()?.getPlayerState?.()}`, `loaded ${ahead.join(' ') || 'nothing'}`,
      video.muted ? 'muted' : `volume ${video.volume}`,
      ...(video.error ? [`error ${video.error.code} ${video.error.message}`] : []),
      ...(video.closest('.ad-showing') ? ['ad'] : []),
    ].join(', ');
  }

  function stop() {
    wanted = null;
    allowed = false;
    player()?.pauseVideo?.();
    document.querySelector('video.html5-main-video')?.pause();
  }

  const LABELS = {
    highres: '4320p', hd2880: '2880p', hd2160: '2160p', hd1440: '1440p', hd1080: '1080p',
    hd720: '720p', large: '480p', medium: '360p', small: '240p', tiny: '144p',
  };

  function quality() {
    const video = document.querySelector('video.html5-main-video');
    const levels = new Map();
    for (const item of player()?.getAvailableQualityData?.() ?? []) {
      // Skips versions reserved for Premium members.
      if (item.isPlayable === false || item.paygatedQualityDetails) continue;
      if (LABELS[item.quality] && !levels.has(item.quality)) {
        levels.set(item.quality, item.qualityLabel || LABELS[item.quality]);
      }
    }
    if (!levels.size) {
      for (const id of player()?.getAvailableQualityLevels?.() ?? []) {
        if (LABELS[id]) levels.set(id, LABELS[id]);
      }
    }
    return {
      levels: Array.from(levels, ([id, label]) => ({ id, label })),
      player: `${player()?.getPlayerSize?.()?.width ?? 0}x${player()?.getPlayerSize?.()?.height ?? 0}`,
      picture: `${video?.videoWidth ?? 0}x${video?.videoHeight ?? 0}`,
      source: video?.currentSrc?.startsWith('blob:') ? 'adaptive'
        : /m3u8|\/manifest\//.test(video?.currentSrc ?? '') ? 'HLS' : 'single file',
    };
  }

  function setQuality(id) {
    player()?.setPlaybackQualityRange?.(id, id);
  }

  const captionList = () => player()?.getPlayerResponse?.()?.captions?.playerCaptionsTracklistRenderer;
  const text = (value) => value?.simpleText ?? value?.runs?.map((run) => run.text).join('') ?? '';

  function captions() {
    const list = captionList();
    return {
      tracks: (list?.captionTracks ?? []).map((track) => ({
        id: track.vssId, name: text(track.name), language: track.languageCode, automatic: track.kind === 'asr',
      })),
      languages: (list?.translationLanguages ?? []).map((language) => ({
        id: language.languageCode, name: text(language.languageName),
      })),
    };
  }

  async function setCaptions(id, translation) {
    const ready = () => Boolean(player()?.getOptions?.()?.includes('captions'));
    if (!id) {
      if (ready()) player().setOption('captions', 'track', {});
      return true;
    }
    const track = captionList()?.captionTracks?.find((item) => item.vssId === id);
    if (!track) return false;
    // The part of the player that draws captions loads only when needed.
    if (!ready()) {
      player()?.loadModule?.('captions');
      if (!await until(ready, 4000)) return false;
    }
    const own = player().getOption('captions', 'tracklist', { includeAsr: true })
      ?.find((item) => (item.vss_id ?? item.vssId) === id);
    player().setOption('captions', 'track', {
      ...(own ?? { languageCode: track.languageCode, kind: track.kind ?? '', vss_id: id }),
      ...(translation.id && {
        translationLanguage: { languageCode: translation.id, languageName: translation.name },
      }),
    });
    return true;
  }

  function setCaptionStyle(size, color, opacity) {
    player()?.updateSubtitlesUserSettings?.({
      fontSizeIncrement: size, color, background: '#080808', backgroundOpacity: opacity,
    });
    if (player()?.getOptions?.()?.includes('captions')) player().setOption('captions', 'fontSize', size);
  }

  window.__silver = {
    request, play, stop, quality, setQuality, captions, setCaptions, setCaptionStyle,
  };

  document.addEventListener('play', (event) => {
    if (!allowed) event.target.pause();
  }, true);

  // Show only the picture and captions; everything else is native.
  const style = document.createElement('style');
  style.textContent = `
    html, body { background: #000 !important; overflow: hidden !important; }
    /* The Mac would otherwise show the page's tooltips and links. */
    html, body * { pointer-events: none !important; }
    body * { visibility: hidden !important; }
    #player-container-id, #player, #movie_player, .html5-video-container, video.html5-main-video {
      display: block !important; position: fixed !important; inset: 0 !important;
      width: 100vw !important; height: 100vh !important; max-width: none !important;
      max-height: none !important; margin: 0 !important; padding: 0 !important;
      transform: none !important; }
    video.html5-main-video { visibility: visible !important; object-fit: contain !important; }
    .ytp-caption-window-container, .ytp-caption-window-container * { visibility: visible !important; }`;
  const addStyle = () => document.documentElement.append(style);
  if (document.documentElement) addStyle();
  else document.addEventListener('DOMContentLoaded', addStyle);
})();
