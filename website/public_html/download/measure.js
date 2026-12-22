// A random key lives only in this document. Every update repeats the initial
// button pair and all earlier milestones so losing one POST cannot split a pair.
(() => {
  if (navigator.globalPrivacyControl || navigator.doNotTrack === '1') return;
  const ua = navigator.userAgent || '';
  const device = /android/i.test(ua) ? 'android' :
    /iphone|ipad|ipod/i.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1) ? 'ios' : 'other';
  const query = new URLSearchParams(location.search);
  let host = '';
  try { host = new URL(document.referrer).hostname; } catch {}
  const inTikTok = /tiktok|musical_ly|bytedancewebview|trill\//i.test(ua);
  const browser = inTikTok ? 'tt' : /Instagram|FBAN|FBAV/i.test(ua) ? 'meta' : 'other';
  const tag = query.get('utm_source') || '';
  const source = tag === 'gymfeed_check' ? 'test' :
    /^tiktok$/i.test(tag) || query.has('ttclid') ? 'tagged' :
    /^(instagram|ig|facebook|fb|meta)$/i.test(tag) || query.has('fbclid') ? 'meta' :
    inTikTok || /(^|\.)tiktok\.com$/i.test(host) ? 'tiktok' :
    browser === 'meta' || /(^|\.)(instagram|facebook)\.com$/i.test(host) ? 'meta' :
    host ? 'referral' : 'unknown';
  const layout = document.documentElement.dataset.layout === 'dual1' ? 'dual1' : 'unmarked';
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  const id = Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');
  const cards = [...document.querySelectorAll('[data-destination]')];
  const events = new Set();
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
    let valid = width > 0 && height > 0 && cards.length === 2;
    const fits = [];
    for (const card of cards) {
      const r = card.getBoundingClientRect();
      if (!(r.width > 0 && r.height > 0)) valid = false;
      else if (r.top >= y - 0.5 && r.bottom <= y + height + 0.5 &&
               r.left >= x - 0.5 && r.right <= x + width + 0.5) fits.push(card.dataset.destination);
    }
    const pair = !valid ? 'unknown' : fits.length === 2 ? 'both' : fits[0] || 'neither';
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
