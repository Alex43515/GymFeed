// A random key lives only in this document. Every update repeats the initial
// button pair and all earlier milestones so losing one POST cannot split a pair.
(() => {
  const layout = ['dual1','dual2'].includes(document.documentElement.dataset.layout)
    ? document.documentElement.dataset.layout : 'unmarked';
  const cards = [...document.querySelectorAll('[data-destination]')];
  function route(source) {
    if (layout !== 'dual2') return;
    for (const card of cards) {
      card.href = '/download/go.php?store=' + card.dataset.destination + '&src=' + source;
    }
  }
  if (navigator.globalPrivacyControl || navigator.doNotTrack === '1') {
    route('off');
    return;
  }
  const ua = navigator.userAgent || '';
  const device = /android/i.test(ua) ? 'android' :
    /iphone|ipad|ipod/i.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1) ? 'ios' : 'other';
  const query = new URLSearchParams(location.search);
  let host = '';
  try { host = new URL(document.referrer).hostname; } catch {}
  const inTikTok = /tiktok|musical_ly|bytedancewebview|trill\//i.test(ua);
  const browser = inTikTok ? 'tt' : /Instagram|FBAN|FBAV/i.test(ua) ? 'meta' : 'other';
  const tag = query.get('utm_source') || '';
  const ad = !!query.get('ttclid')?.trim() || (/^tiktok$/i.test(tag) &&
    /^(paid_social|cpc|paid)$/i.test(query.get('utm_medium') || ''));
  const source = tag === 'gymfeed_check' ? 'test' :
    ad ? 'tt_ad' :
    /^tiktok$/i.test(tag) || query.has('ttclid') ? 'tagged' :
    /^(instagram|ig|facebook|fb|meta)$/i.test(tag) || query.has('fbclid') ? 'meta' :
    inTikTok || /(^|\.)tiktok\.com$/i.test(host) ? 'tiktok' :
    browser === 'meta' || /(^|\.)(instagram|facebook)\.com$/i.test(host) ? 'meta' :
    host ? 'referral' : 'unknown';
  route(source);
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  const id = Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');

  const events = new Set();
  if (performance.getEntriesByType?.('navigation')?.[0]?.type === 'back_forward') events.add('history_load');
  let first, started, since, timer, elapsed = 0, clicked = false;
  let previous = '', scheduled = false;
  function send() {
    if (!first || performance.now() - started >= 3600000) return;
    const body = JSON.stringify({v:2, id, layout, source, device, browser, first, events:[...events]});
    if (body === previous) return;
    previous = body;
    const url = '/download/count.php';
    try { if (navigator.sendBeacon?.(url, body)) return; } catch {}
    try {
      fetch(url, {method:'POST', body, credentials:'omit', keepalive:true})
        .then(r => { if (!r.ok && previous === body) previous = ''; })
        .catch(() => { if (previous === body) previous = ''; });
    } catch { previous = ''; }
  }
  // The two full tap targets must fit in the same visual viewport.
  function sample() {
    if (document.visibilityState !== 'visible' || clicked) return;
    const vp = window.visualViewport;
    const x = vp?.offsetLeft ?? 0, y = vp?.offsetTop ?? 0;
    const width = vp?.width ?? innerWidth, height = vp?.height ?? innerHeight;
    const rects = cards.map(card => card.getBoundingClientRect());
    const noViewport = !(width > 0 && height > 0);
    const noTargets = rects.length !== 2 || rects.some(r => !(r.width > 0 && r.height > 0));
    const valid = !noViewport && !noTargets;
    const fits = valid ? cards.filter((card,i) => {
      const r = rects[i];
      return r.top >= y - 0.5 && r.bottom <= y + height + 0.5 &&
        r.left >= x - 0.5 && r.right <= x + width + 0.5;
    }).map(card => card.dataset.destination) : [];
    const pair = !valid ? 'unknown' : fits.length === 2 ? 'both' : fits[0] || 'neither';
    if (!first && !valid) {
      if (noViewport) events.add('empty_viewport');
      if (noTargets) events.add('empty_targets');
      // Layout bounds are a diagnostic only. Never substitute them for actual viewport visibility.
      if (noViewport && !noTargets && rects.every(r => r.top >= 0 && r.left >= 0 &&
          r.bottom <= innerHeight && r.right <= innerWidth)) events.add('layout_fits');
      for (const delay of [150, 750, 2000]) setTimeout(sample, delay);
    }
    if (first === 'unknown' && valid) events.add('recovered');
    if (!first) {
      first = pair;
      started = performance.now();
    }
    if (valid) for (const name of fits) events.add('seen_' + name);
    if (pair === 'both') events.add('both');
    send();
  }
  function schedule() {
    if (scheduled || clicked || document.visibilityState !== 'visible') return;
    scheduled = true;
    requestAnimationFrame(() => { scheduled = false; sample(); });
  }
  function visibility() {
    clearTimeout(timer);
    if (since !== undefined) elapsed += performance.now() - since;
    since = undefined;
    if (document.visibilityState !== 'visible') {
      if (clicked) { events.add('hidden_after'); send(); }
      return;
    }
    if (clicked) {
      if (events.has('hidden_after')) { events.add('returned'); send(); }
      return;
    }
    since = performance.now();
    sample();
    if (!events.has('five_seconds')) timer = setTimeout(() => {
      if (!clicked && document.visibilityState === 'visible') {
        if (first === 'unknown' && !events.has('recovered')) sample();
        if (first === 'unknown' && !events.has('recovered')) events.add('unresolved');
        events.add('five_seconds');
        sample();
      }
    }, Math.max(0, 5000 - elapsed));
  }
  // Some webviews signal pagehide without a visibility change.
  addEventListener('pagehide', () => {
    if (clicked) { events.add('hidden_after'); send(); }
  });
  addEventListener('pageshow', () => {
    if (clicked && events.has('hidden_after') && document.visibilityState === 'visible') {
      events.add('returned');
      send();
    }
  });
  function follow(e) {
    if ((e.type === 'auxclick' && e.button !== 1) || clicked || e.defaultPrevented) return;
    const link = e.target.closest('a');
    if (!link) return;
    if (!first) sample();
    const destination = link.dataset.destination;
    if (destination === 'apple' || destination === 'play') {
      events.add(destination);
      clicked = true;
      clearTimeout(timer);
    } else if (link.pathname === '/') events.add('home');
    else if (link.pathname === '/support/' || link.protocol === 'mailto:') events.add('help');
    send();
  }
  function interact(e) {
    if (!e.isTrusted || clicked || !first) return;
    events.add('input');
    send();
  }
  for (const name of ['pointerdown','keydown']) document.addEventListener(name, interact, {passive:true});
  document.addEventListener('click', follow, true);
  document.addEventListener('auxclick', follow, true);
  document.addEventListener('visibilitychange', visibility);
  for (const name of ['load','scroll','resize']) addEventListener(name, schedule, {passive:true});
  for (const name of ['resize','scroll']) window.visualViewport?.addEventListener(name, schedule);
  if (window.ResizeObserver) {
    const observer = new ResizeObserver(schedule);
    for (const card of cards) observer.observe(card);
  }
  document.fonts?.ready.then(schedule);
  visibility();
})();
