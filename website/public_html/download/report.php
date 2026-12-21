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
header b,em{color:#81ebb5;font-style:normal}header b{letter-spacing:-1px;font-size:23px}h1{font-size:clamp(30px,5vw,49px);letter-spacing:-.04em;margin:1em 0 .4em;line-height:1.12}
p,small,footer,header span{color:#adbabc}small,footer{font-size:14px}nav{justify-content:start;margin:24px 0 12px}
select,input,button{border:1px solid #435055;border-radius:10px;background:#182224;color:inherit;font:inherit;max-width:100%;padding:10px}
button{color:#081e15;background:#81ebb5;font-weight:700;cursor:pointer}section{display:grid;grid-template-columns:repeat(3,1fr);gap:10px}
article{background:#162022;padding:18px;border-radius:16px}strong{display:block;font-size:clamp(23px,4vw,36px);letter-spacing:-1px}article:nth-child(2) strong{color:#81ebb5}
h2{font-size:19px;margin-top:30px}.row{display:grid;grid-template-columns:1fr auto;gap:4px;margin:18px 0}.bar{height:7px;background:#233034;grid-column:1/-1;border-radius:6px;overflow:hidden}
.bar div{height:100%;background:#81ebb5}table{width:100%;border-collapse:collapse;text-align:right;font-variant-numeric:tabular-nums}
th,td{padding:9px 5px;border-bottom:1px solid #293538}th:first-child,td:first-child{text-align:left}footer{margin-top:32px}form{display:flex;flex-wrap:wrap;gap:8px}
@media(max-width:640px){article{padding:11px}section{grid-template-columns:1fr 1fr}article:last-child{grid-column:1/-1}select{flex:auto}table{font-size:13px}}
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
?>
<small>Podaci do <?= date('d.m.Y. H:i') ?> · Osveži stranicu za nov presek.</small>
<nav>
<select id="period" aria-label="Period"><option value="1">Danas</option><option value="-1">Juče</option><option selected value="7">Poslednjih 7 dana</option><option value="30">Poslednjih 30 dana</option></select>
<select id="source" aria-label="Izvor"><option value="">Svi izvori</option><option value="tt">TikTok ukupno</option><option value="tagged">TikTok oznaka u linku</option><option value="tiktok">Verovatno TikTok</option><option value="referral">Ostali sajtovi</option><option value="unknown">Nepoznat izvor</option><option value="test">Provera merenja</option></select>
<select id="device" aria-label="Uređaj"><option value="">Svi uređaji</option><option value="android">Android</option><option value="ios">iPhone i iPad</option><option value="other">Ostalo</option></select>
</nav>
<section><article>Otvaranja<strong id="views"></strong></article><article>Klik na prodavnicu<strong id="clicks"></strong></article><article>Bez zabeleženog klika<strong id="missed"></strong></article></section>
<p id="status"></p>
<h2>Šta je bilo vidljivo i šta su posetioci uradili</h2>
<div id="bars"></div>
<small>Procenti su u odnosu na sva otvaranja u izboru. Brojimo prikaz dugmeta kada je na ekranu vidljiv ceo naziv prodavnice. Jedna poseta može da vidi oba dugmeta.</small>
<h2>Po danima</h2>
<table><thead><tr><th>Datum</th><th>Posete</th><th>Play</th><th>Apple</th><th>Klikovi %</th></tr></thead><tbody id="daily"></tbody></table>
<footer>Po otvaranju brojimo samo prvi izbor prodavnice. Ponovno učitavanje pokreće novu posetu. Klik ne potvrđuje instalaciju. Blokiranje merenja, prekidi mreže i otvorene stranice mogu uticati na brojke. TikTok izvor može uključiti i organske posete. Neki pregledači ne prosleđuju izvor.</footer>
<script nonce="<?= $nonce ?>">
const days = <?= json_encode($days, JSON_HEX_TAG|JSON_HEX_AMP|JSON_HEX_QUOT|JSON_HEX_APOS) ?>;
const el = id => document.getElementById(id);
const fmt = n => n.toLocaleString('sr-Latn');
const pct = (n,d) => d ? (100*n/d).toFixed(1).replace('.',',')+'%' : '—';
function insight(device, total) {
  if(device!=='ios' && device!=='android') return 'Izaberi Android ili iPhone i iPad da proveriš koliko često je odgovarajuće dugme bilo vidljivo.';
  const apple=device==='ios', seen=apple?total.seen_apple:total.seen_play;
  return 'U '+fmt(total.view-seen)+' od '+fmt(total.view)+' poseta nije zabeležen prikaz dugmeta za '+(apple?'App Store':'Google Play')+'.';
}
function render() {
  const period = Number(el('period').value), source = el('source').value, device = el('device').value;
  const total = {view:0,play:0,apple:0,seen_play:0,seen_apple:0,five_seconds:0,home:0,help:0};
  el('daily').replaceChildren();
  for (const [date,sources] of Object.entries(days).slice(period<0?1:0,period<0?2:period)) {
    const row = {view:0,play:0,apple:0};
    for (const [src,devices] of Object.entries(sources)) {
      if (src === 'test' && source !== 'test') continue;
      if (source && !(source==='tt' ? ['tagged','tiktok'].includes(src) : source===src)) continue;
      for (const [os,counts] of Object.entries(devices)) {
        if (device && os!==device) continue;
        for (const k of Object.keys(total)) total[k] += counts[k] || 0;
        for (const k of Object.keys(row)) row[k] += counts[k] || 0;
      }
    }
    if (!row.view && !row.play && !row.apple) continue;
    const tr=el('daily').insertRow();
    for(const v of [date.slice(5).split('-').reverse().join('.')+'.',fmt(row.view),fmt(row.play),fmt(row.apple),pct(row.play+row.apple,row.view)]) tr.insertCell().textContent=v;
  }
  const n=total.view, clicked=total.apple+total.play;
  el('views').textContent=fmt(n);
  el('clicks').textContent=fmt(clicked)+' · '+pct(clicked,n);
  el('missed').textContent=n && n>=clicked ? fmt(n-clicked) : '—';
  el('status').textContent=Object.values(total).some(v=>v>n) ? 'Nedostaju pojedina merenja otvaranja. Proveri ponovo kasnije.' : n ? insight(device,total) : 'Još nema izmerenih poseta za ovaj izbor.';
  el('bars').replaceChildren();
  for (const [key,label] of Object.entries({seen_play:'Google Play vidljiv',play:'Klik na Google Play',seen_apple:'App Store vidljiv',apple:'Klik na App Store',five_seconds:'Još bez izbora posle 5 sekundi',home:'Klik na početnu',help:'Klik na podršku'})) {
    const r=document.createElement('div'); r.className='row';
    r.innerHTML='<span></span><em></em><div class="bar"><div></div></div>';
    r.firstElementChild.textContent=label;
    r.querySelector('em').textContent=fmt(total[key])+' · '+pct(total[key],n);
    r.querySelector('.bar div').style.width=Math.min(100,total[key]*100/(n||1))+'%';
    el('bars').append(r);
  }
}
document.querySelectorAll('select').forEach(s=>s.addEventListener('change',render));
render();
</script>
<?php endif; ?>
</body></html>
