// One page load, no cross-page or persistent ID. Store links work without this script.
(() => {
  if (navigator.globalPrivacyControl || navigator.doNotTrack === '1') return;
  const ua = navigator.userAgent || '';
  const device = /android/i.test(ua) ? 'android' :
    /iphone|ipad|ipod/i.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1) ? 'ios' : 'other';
  const query = new URLSearchParams(location.search);
  let host = '';
  try { host = new URL(document.referrer).hostname; } catch {}
  // A TikTok webview alone is not evidence of a paid campaign.
  const source = query.get('utm_source') === 'gymfeed_check' ? 'test' :
    /^tiktok$/i.test(query.get('utm_source')) || query.has('ttclid') ? 'tagged' :
    /tiktok|musical_ly|bytedancewebview|trill\//i.test(ua) || /(^|\.)tiktok\.com$/i.test(host) ? 'tiktok' :
    host ? 'referral' : 'unknown';
  const sent = new Set();
  const endpoint = '/download/count.php';
  let day = '';
  try { day = new Date().toLocaleDateString('sv-SE', { timeZone: 'Europe/Belgrade' }); } catch {}
  function count(event) {
    if (sent.has(event)) return;
    sent.add(event);
    const body = JSON.stringify({ event, source, device, day });
    try {
      if (navigator.sendBeacon?.(endpoint, body)) return;
    } catch {}
    try {
      fetch(endpoint, { method: 'POST', body, keepalive: true, credentials: 'omit' }).catch(() => {});
    } catch {}
  }
  let timer, since, elapsed = 0, clicked = false;
  const cards = document.querySelectorAll('[data-destination]');
  function checkCards() {
    if (document.visibilityState !== 'visible') return;
    for (const card of cards) {
      const r = card.querySelector('strong').getBoundingClientRect();
      if (r.height > 0 && r.top >= 0 && r.bottom <= innerHeight && r.left >= 0 && r.right <= innerWidth) {
        count('seen_' + card.dataset.destination);
      }
    }
  }
  function visibility() {
    clearTimeout(timer);
    if (since !== undefined) elapsed += performance.now() - since;
    since = undefined;
    if (document.visibilityState !== 'visible') return;
    count('view');
    checkCards();
    since = performance.now();
    if (!clicked) timer = setTimeout(() => {
      if (!clicked && document.visibilityState === 'visible') count('five_seconds');
    }, Math.max(0, 5000 - elapsed));
  }
  document.addEventListener('visibilitychange', visibility);
  addEventListener('scroll', checkCards, { passive: true });
  addEventListener('resize', checkCards);
  addEventListener('load', checkCards);
  if (window.IntersectionObserver) {
    const observer = new IntersectionObserver(checkCards, { threshold: [0, 1] });
    cards.forEach(card => observer.observe(card.querySelector('strong')));
  }
  function follow(e) {
    if (e.type === 'auxclick' && e.button !== 1) return;
    const link = e.target.closest('a');
    if (!link || e.defaultPrevented || clicked) return;
    count('view');
    const destination = link.dataset.destination;
    if (!destination) {
      if (link.pathname === '/') count('home');
      else if (link.pathname === '/support/' || link.protocol === 'mailto:') count('help');
      return;
    }
    clicked = true;
    clearTimeout(timer);
    count(destination);
  }
  document.addEventListener('click', follow);
  document.addEventListener('auxclick', follow);
  visibility();
})();
