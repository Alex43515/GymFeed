<?php
declare(strict_types=1);
ini_set('display_errors', '0');
date_default_timezone_set('Europe/Belgrade');
header('Cache-Control: private, no-store');
header('X-Robots-Tag: noindex, nofollow');
header('Referrer-Policy: no-referrer');
header('X-Content-Type-Options: nosniff');
$nonce = base64_encode(random_bytes(18));
header("Content-Security-Policy: default-src 'none'; script-src 'nonce-$nonce'; style-src 'nonce-$nonce'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'");
$dir = dirname(__DIR__, 2) . '/.gymfeed-download';
$hash = is_file("$dir/access.sha256") ? trim((string)file_get_contents("$dir/access.sha256")) : '';
$key = $_POST['key'] ?? '';
$ok = is_string($key) && strlen($key) >= 32 && hash_equals($hash, hash('sha256', $key));
if (!$ok && $_SERVER['REQUEST_METHOD'] === 'POST') http_response_code(403);
?>
<!doctype html><html lang="sr-Latn"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>GymFeed · Put do prodavnice</title>
<style nonce="<?= $nonce ?>">
*{box-sizing:border-box}body{margin:0 auto;background:#0c1112;color:#f4f7f6;font:16px/1.5 system-ui;max-width:1050px;padding:5vh 5vw 8vh}
header,nav{display:flex;gap:14px;flex-wrap:wrap;align-items:center;justify-content:space-between}
header b,em,small a{color:#81ebb5;font-style:normal}header b{letter-spacing:-1px;font-size:23px}h1{font-size:clamp(30px,5vw,49px);letter-spacing:-.04em;margin:1em 0 .4em;line-height:1.12}
p,small,footer,header span{color:#adbabc}small,footer{font-size:14px}nav{justify-content:start;margin:24px 0 12px}
select,input,button{border:1px solid #435055;border-radius:10px;background:#182224;color:inherit;font:inherit;max-width:100%;padding:10px}
button{color:#081e15;background:#81ebb5;font-weight:700;cursor:pointer}section{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}
article{background:#162022;padding:18px;border-radius:16px}strong{display:block;font-size:clamp(23px,4vw,36px);letter-spacing:-1px}article:nth-child(2) strong{color:#81ebb5}
h2{font-size:19px;margin-top:30px}.row{display:grid;grid-template-columns:1fr auto;gap:4px;margin:18px 0}.bar{height:7px;background:#233034;grid-column:1/-1;border-radius:6px;overflow:hidden}
.bar div{height:100%;background:#81ebb5}table{width:100%;border-collapse:collapse;text-align:right;font-variant-numeric:tabular-nums}
th,td{padding:9px 5px;border-bottom:1px solid #293538}th:first-child,td:first-child{text-align:left}footer{margin-top:32px}form{display:flex;flex-wrap:wrap;gap:8px}
@media(max-width:640px){article{padding:11px}section{grid-template-columns:1fr 1fr}article:last-child{grid-column:1/-1}select{flex:auto}table{font-size:13px}}

[hidden]{display:none!important}nav{gap:9px}select{font-size:14px;min-height:43px}
section{margin-top:18px}article{min-width:0}article strong{font-size:clamp(23px,3vw,32px)}
#status{background:#121f1a;border-left:3px solid #81ebb5;padding:15px 18px;color:#e1eee8}
.grid{display:grid;gap:28px;grid-template-columns:1fr 1fr}.grid h2{margin-bottom:8px}
.row span{overflow-wrap:anywhere}.row em{font-variant-numeric:tabular-nums;white-space:nowrap}
.table{overflow:auto;max-height:390px}thead th{position:sticky;top:0;background:#0c1112}
#summary{display:flex;flex-wrap:wrap;gap:14px;color:#b9c9c3;font-size:14px}
#summary b{color:#fff}#note{line-height:1.5}small{display:block}
@media(max-width:760px){.grid{grid-template-columns:1fr;gap:0}body{font-size:14px}nav select{max-width:100%}strong{font-size:23px}th,td{white-space:nowrap}article:nth-child(2) strong{font-size:21px}}
</style></head><body>
<header><b>GymFeed</b><span>Preuzimanje · Beograd</span></header>
<h1>Put do prodavnice</h1>
<?php if (!$ok): ?>
<p><?= $_SERVER['REQUEST_METHOD'] === 'POST' ? 'Pristup nije odobren.' : 'Privatni izveštaj za gymfeed.io/download' ?></p>
<form method="post"><input type="password" name="key" autocomplete="current-password" placeholder="Pristupni ključ" aria-label="Pristupni ključ" required><button>Otvori izveštaj</button></form>
<?php else:
$days = [];
for ($i=0; $i<30; $i++) {
    $day = date('Y-m-d', strtotime("-$i days"));
    $path = "$dir/$day.json";
    $days[$day] = is_file($path) ? json_decode(file_get_contents($path), true) : [];
    if (!is_array($days[$day])) { http_response_code(503); exit('Greška pri čitanju izveštaja.'); }
}
// The replay cache stays private even for authenticated report viewers.
$path = "$dir/funnel-v2.json";
$state = is_file($path) ? json_decode(file_get_contents($path), true) : [];
if (!is_array($state)) { http_response_code(503); exit('Greška pri čitanju izveštaja.'); }
$rows = [];
foreach ($state['rows'] ?? [] as $k=>$c) {
    if (isset($days[substr($k,0,10)])) $rows[$k] = $c;
}
foreach ($days as $day=>$_) {
    $path = "$dir/out-$day.json";
    if (!is_file($path)) continue;
    $redirects = json_decode(file_get_contents($path), true);
    if (!is_array($redirects)) { http_response_code(503); exit('Greška pri čitanju preusmerenja.'); }
    foreach ($redirects as $k=>$c) $rows[$k] = ($rows[$k] ?? []) + $c;
}
?>
<small>Podaci do <?= date('d.m.Y. H:i') ?> · Osveži stranicu za nov presek.</small>
<nav>
<select id="version" aria-label="Verzija merenja">
  <option value="dual2">Dugmad i serverska provera</option>
  <option value="dual1">Pre serverske provere · oba dugmeta</option>
  <option value="unmarked">Bez oznake verzije · novo merenje</option>
  <option value="legacy">Ranije merenje · verzije pomešane</option>
</select>
<select id="period" aria-label="Period"><option value="1">Danas</option><option value="-1">Juče</option><option selected value="7">Poslednjih 7 dana</option><option value="30">Poslednjih 30 dana</option></select>
<select id="source" aria-label="Izvor"><option value="">Svi izvori</option><option value="tt">TikTok ukupno</option><option value="tt_ad">TikTok · oznaka oglasa</option><option value="tagged">TikTok oznaka u linku</option><option value="tiktok">Verovatno TikTok</option><option value="meta">Instagram / Facebook</option><option value="referral">Ostali sajtovi</option><option value="unknown">Nepoznat izvor</option><option value="test">Provera merenja</option></select>
<select id="device" aria-label="Uređaj"><option value="">Svi uređaji</option><option value="android">Android</option><option value="ios">iPhone i iPad</option><option value="other">Ostalo</option></select>
<select id="browser" aria-label="Pregledač"><option value="">Svi pregledači</option><option value="tt">TikTok pregledač</option><option value="meta">Instagram / Facebook pregledač</option><option value="other">Ostali ili neprepoznati</option></select>
</nav>
<small id="note"></small>
<section>
  <article>Otvaranja<strong id="views"></strong></article>
  <article>Prvi klik ka prodavnici<strong id="clicks"></strong></article>
  <article>Bez zabeleženog klika<strong id="missed"></strong></article>
</section>
<div id="redirects" hidden>
  <h2>Preusmerenja ka prodavnicama · server</h2>
  <section>
    <article>Google Play<strong id="outPlay"></strong></article>
    <article>App Store<strong id="outApple"></strong></article>
    <article>Sa oznakom TikTok oglasa<strong id="outAds"></strong></article>
  </section>
  <p id="outSummary"></p>
  <small>Server broji zahteve i kad izostane prijava klika sa stranice. Isti klik može biti u oba merenja, pa se brojevi ne sabiraju. Moguća su ponavljanja i automatske posete. Oznaka oglasa znači da je link imao ttclid ili TikTok oznaku plaćenog saobraćaja. Ne potvrđuje instalaciju ili registraciju.</small>
</div>
<p id="status" role="status"></p>
<div id="summary"></div>
<h2>Registracije preko TikToka</h2>
<small><a href="https://supabase.com/dashboard/project/bzinwojowkxavfzilvat/editor/32917?schema=acquisition" target="_blank" rel="noopener noreferrer">Otvori dnevni izveštaj u Supabase-u ↗</a> · Potreban je pristup projektu GymFeed.</small>
<small>Kolona <b>play_ad_tag</b> prikazuje potvrđene naloge sa oznakom oglasa iz Google Play-a, a <b>reported_ad</b> odgovore korisnika. Kolona <b>unique_with_ad_signal</b> broji svaki nalog iz te dve grupe jednom. Datumi se odnose na registraciju. Filteri ove stranice se ne prenose.</small>
<div class="grid">
  <div id="initial">
    <h2>Prvi prikaz stranice</h2>
    <small>Jedno zajedničko merenje oba dugmeta po otvaranju. Svako otvaranje ulazi u samo jednu grupu.</small>
    <div id="pairs"></div>
  </div>
  <div>
    <h2 id="visibility"></h2>
    <small id="definition"></small>
    <div id="seen"></div>
  </div>
</div>
<div id="missing" hidden>
  <h2>Zašto je prvo merenje bilo nepotpuno?</h2>
  <small>Procenti su u odnosu na neuspela prva merenja. Razlozi mogu da se preklapaju. Neka ranija učitavanja nemaju detalje. Veličina sadržaja stranice sama ne potvrđuje šta je prikazano na uređaju.</small>
  <div id="reasons"></div>
</div>
<h2>Šta se dogodilo tokom posete</h2>
<div id="bars"></div>
<small id="explain"></small>
<div id="hours">
  <h2>Po satu · Beograd</h2>
  <small>Prvi klik pripada satu otvaranja stranice, a preusmerenje satu zahteva na serveru. Prvi i tekući sat mogu biti nepotpuni.</small>
  <div class="table"><table><thead><tr><th>Dan i sat</th><th>Posete</th><th>Oba odmah</th><th>Play ↗</th><th>Apple ↗</th><th>Klikovi %</th><th>Server ↗</th></tr></thead><tbody id="hourly"></tbody></table></div>
</div>
<h2>Po danima</h2>
<div class="table"><table><thead><tr><th>Datum</th><th>Posete</th><th>Play ↗</th><th>Apple ↗</th><th>Klikovi %</th><th>Server ↗</th></tr></thead><tbody id="daily"></tbody></table></div>
<footer>Po učitavanju brojimo samo prvi izbor prodavnice. Klik ne potvrđuje otvaranje prodavnice ni instalaciju. Ponovno učitavanje je nova poseta. Blokiranje merenja, prekidi mreže i automatski saobraćaj mogu uticati na zbir. Oznaka u linku ne garantuje plaćenu posetu. Pregledač procenjujemo iz podataka koje sam prijavi. Test posete su odvojene.</footer>
<script nonce="<?= $nonce ?>">
const days = <?= json_encode($days, JSON_HEX_TAG|JSON_HEX_AMP|JSON_HEX_QUOT|JSON_HEX_APOS) ?>;
const rows = <?= json_encode($rows, JSON_HEX_TAG|JSON_HEX_AMP|JSON_HEX_QUOT|JSON_HEX_APOS) ?>;
const since = <?= json_encode($state['since'] ?? '', JSON_HEX_TAG|JSON_HEX_AMP|JSON_HEX_QUOT|JSON_HEX_APOS) ?>;
const el = id => document.getElementById(id);
const fmt = n => n.toLocaleString('sr-Latn');
const pct = (n,d) => d && n <= d ? (100*n/d).toFixed(2).replace('.',',')+'%' : '—';
const pairLabels = {first_both:'Oba dugmeta',first_play:'Samo Google Play',first_apple:'Samo App Store',first_neither:'Nijedno u celosti',first_unknown:'Nije moguće izmeriti'};
const clicks = {play:'Klik na Google Play',apple:'Klik na App Store'};
const extra = {five_seconds:'Pet sekundi bez izbora prodavnice',home:'Klik na početnu',help:'Klik na podršku'};
function collect(period, source, device, browser, version) {
  const dates = Object.keys(days).slice(period < 0 ? 1 : 0, period < 0 ? 2 : period);
  const total = {}, daily = {}, hourly = {};
  function add(date, hour, src, os, counts) {
    if (!dates.includes(date) || (device && device !== os)) return;
    if (src === 'test' && source !== 'test') return;
    if (source && !(source === 'tt' ? ['tt_ad','tagged','tiktok'].includes(src) : source === src)) return;
    const groups = [total, daily[date] ??= {}];
    if (hour) groups.push(hourly[date+' '+hour] ??= {});
    for (const group of groups) {
      if (src === 'tt_ad') group.outAds = (group.outAds || 0) + (counts.server_play || 0) + (counts.server_apple || 0);
      for (const [name,n] of Object.entries(counts)) group[name] = (group[name] || 0) + n;
    }
  }
  if (version === 'legacy') {
    for (const date of dates) for (const [src,devices] of Object.entries(days[date])) {
      for (const [os,counts] of Object.entries(devices)) add(date, '', src, os, counts);
    }
  } else {
    for (const [key,counts] of Object.entries(rows)) {
      const [date,hour,layout,src,os,client] = key.split('|');
      if (version === layout && (!browser || browser === client)) add(date, hour, src, os, counts);
    }
  }
  return {total,daily,hourly};
}
function chart(id, labels, values, n) {
  el(id).replaceChildren();
  for (const [key,label] of Object.entries(labels)) {
    const amount = values[key] || 0;
    const r = document.createElement('div');
    r.className = 'row';
    r.innerHTML = '<span></span><em></em><div class="bar"><div></div></div>';
    r.firstElementChild.textContent = label;
    r.querySelector('em').textContent = fmt(amount)+' · '+pct(amount,n);
    r.querySelector('.bar div').style.width = Math.min(100,amount*100/(n||1))+'%';
    el(id).append(r);
  }
}
function table(id, groups) {
  el(id).replaceChildren();
  for (const key of Object.keys(groups).sort().reverse()) {
    const c = groups[key], n = c.view || 0, a = c.apple || 0, p = c.play || 0;
    const time = key.slice(8,10)+'.'+key.slice(5,7)+'.'+(id==='hourly'?' '+key.slice(11)+':00':'');
    const values = [time,fmt(n)];
    if (id === 'hourly') values.push(pct(c.first_both || 0,n));
    const tr = el(id).insertRow();
    const out = el('version').value === 'dual2' ? fmt((c.server_play||0)+(c.server_apple||0)) : '—';
    for (const value of [...values,fmt(p),fmt(a),pct(p+a,n),out]) tr.insertCell().textContent = value;
  }
}
function render() {
  const version = el('version').value, old = version === 'legacy';
  el('browser').disabled = old;
  el('initial').hidden = el('hours').hidden = old;
  const {total:t,daily,hourly} = collect(Number(el('period').value),el('source').value,el('device').value,el('browser').value,version);
  const n = t.view || 0, clicked = (t.apple || 0) + (t.play || 0);
  el('note').textContent = old ? 'Prethodna skripta je slala nazive prodavnica odvojeno i nije beležila verziju stranice ni sat. Obuhvata i ranija učitavanja novog dizajna.' :
    version === 'dual2' ? 'Samo otvaranja nove verzije sa serverskom proverom. Za starije podatke promeni verziju merenja.' :
    (since ? 'Novo merenje od '+since+' po vremenu u Beogradu. ' : '') +
    (version === 'dual1' ? 'Prikazane su samo posete stranici sa dva dugmeta i oznakom verzije.' : 'Ova učitavanja nemaju oznaku verzije stranice.');
  el('redirects').hidden = version !== 'dual2';
  el('outPlay').textContent = fmt(t.server_play||0);
  el('outApple').textContent = fmt(t.server_apple||0);
  el('outAds').textContent = fmt(t.outAds||0);
  el('outSummary').textContent = 'Ukupno zahteva za preusmerenje — '+fmt((t.server_play||0)+(t.server_apple||0))+
    '. Pregledač je prijavio radnju korisnika za '+fmt(t.server_activated||0)+' zahteva. Neki pregledači izostavljaju taj podatak.';
  el('views').textContent = fmt(n);
  el('clicks').textContent = fmt(clicked)+' · '+pct(clicked,n);
  el('missed').textContent = n && n>=clicked ? fmt(n-clicked) : '—';
  el('status').textContent = !n ? 'Skripta na stranici još nije prijavila otvaranja za ovaj izbor.' : old ?
    'Propušten zapis nije dokaz da dugme nije bilo na ekranu.' :
    'Oba dugmeta u celosti na ekranu pri prvom merenju — '+fmt(t.first_both||0)+' / '+fmt(n)+' ('+pct(t.first_both||0,n)+').';
  el('summary').textContent = old || !n ? '' : 'Broj dodatnih prikaza oba dugmeta kasnije tokom posete iznosi '+fmt((t.both||0)-(t.first_both||0))+'. Merimo položaj dugmadi, bez procene pažnje posetioca.';
  el('missing').hidden = old || !t.first_unknown;
  chart('reasons', {
    empty_viewport:'Pregledač nije prijavio veličinu vidljivog prostora',
    empty_targets:'Nedostaju dimenzije dugmadi',
    layout_fits:'Oba staju u raspored, vidljivi prostor nepoznat',
    recovered:'Merenje uspelo pri kasnijoj proveri',
    unresolved:'Bez uspešnog merenja tokom prvih 5 sekundi'
  },t,t.first_unknown || 0);
  chart('pairs',pairLabels,t,n);
  el('visibility').textContent = old ? 'Staro merenje naziva' : 'Do prvog klika ili kraja merenja';
  el('definition').textContent = old ? 'Beležili smo ceo naziv u vidljivom delu stranice.' : 'Merimo cela dugmad. Uključeni su prvi prikaz, skrolovanje i promene veličine ekrana. Grupe se preklapaju.';
  chart('seen',{seen_play:'Google Play',seen_apple:'App Store',...(!old && {both:'Oba istovremeno'})},t,n);
  chart('bars',{...clicks,...(!old && {input:'Dodir, miš ili taster',hidden_after:'Stranica sklonjena nakon klika',
    returned:'Povratak u istu otvorenu stranicu posle klika',history_load:'Novo učitavanje preko istorije pregledača'}),...extra},t,n);
  el('explain').textContent = 'Procenti su u odnosu na sva izabrana otvaranja.'+
    (old ? '' : ' Promena kartice ili aplikacije takođe može skloniti stranicu. Pratimo najviše prvi sat po učitavanju.');
  table('daily',daily);
  table('hourly',hourly);
}
document.querySelectorAll('select').forEach(s=>s.addEventListener('change',render));
render();
</script>
<?php endif; ?>
</body></html>
