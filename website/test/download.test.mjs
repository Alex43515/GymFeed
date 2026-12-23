import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync, mkdtempSync, cpSync, writeFileSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createHash, randomBytes } from 'node:crypto';
import { spawn } from 'node:child_process';
import { once } from 'node:events';

const dir = new URL('../public_html/download/', import.meta.url);
const script = readFileSync(new URL('measure.js', dir), 'utf8');

test('English is the default even in Serbian browsers, and both store links remain available', () => {
  const html = readFileSync(new URL('index.html', dir), 'utf8');
  const setup = html.match(/<script>([\s\S]*?)<\/script>/)[1];
  assert.match(html, /<html lang="en" data-layout="dual2">/);
  for (const ua of ['Android TikTok', 'iPhone', 'desktop']) {
    const links = [...html.matchAll(/data-destination="(\w+)" href="\/download\/go\.php\?store=\1"/g)].map(m => m[1]);
    const stores = {lastElementChild: links.at(-1), prepend: () => links.reverse()};
    const languages = {children: ['en', 'sr-Latn'].map(lang => ({
      lang, setAttribute() {}, addEventListener(_, callback) { this.click = callback; }
    }))};
    const label = {textContent: 'Download free', dataset: {sr: 'Preuzmi besplatno'}};
    const document = {
      documentElement: {lang:'en'}, body: {classList: {add() {}}},
      querySelector: s => s === '.stores' ? stores : languages,
      querySelectorAll: () => [label]
    };
    vm.runInNewContext(setup, {document, navigator: {userAgent:ua, language:'sr-RS'}, location:{search:'?ttclid=test'}, URLSearchParams});
    assert.deepEqual(links, ua === 'iPhone' ? ['apple', 'play'] : ['play', 'apple']);
    assert.equal(document.documentElement.lang, 'en');
    assert.equal(label.textContent, 'Download free');
    languages.children[1].click();
    assert.equal(label.textContent, 'Preuzmi besplatno');
    languages.children[0].click();
    assert.equal(label.textContent, 'Download free');
  }
});
function page({layout='dual2',hidden=false, dnt=false, broken=false, ua='Android TikTok', search='', height=740}={}) {
  const events=[], handlers={}, timers=new Map();
  let time=0, scroll=0;
  const listen=(k,fn)=>handlers[k]=fn;
  const cards=['play','apple'].map((destination,i)=>({
    dataset:{destination},getBoundingClientRect:()=>({top:550+i*150-scroll,bottom:600+i*150-scroll,
      height:50,width:300,left:35,right:335})
  }));
  const doc={documentElement:{dataset:{layout}},visibilityState:hidden?'hidden':'visible',
    referrer:'',querySelectorAll:()=>cards,addEventListener:listen};
  const visualViewport={width:390,height,offsetTop:0,offsetLeft:0,addEventListener:listen};
  vm.runInNewContext(script,{
    document:doc,crypto:globalThis.crypto,navigator:{userAgent:ua,doNotTrack:dnt?'1':'0',sendBeacon:(url,s)=>{
      if (broken) throw Error();
      events.push(JSON.parse(s)); return true;
    }},location:{search},URL,URLSearchParams,window:{visualViewport},innerHeight:840,innerWidth:390,
    performance:{now:()=>time}, requestAnimationFrame:fn=>fn(),
    addEventListener:listen, setTimeout:(fn,ms)=>{const task=()=>fn();timers.set(task,time+ms);return task}, clearTimeout:task=>timers.delete(task)
  });
  return {events,cards,viewport:visualViewport,latest:()=>events.at(-1),visible:v=>{doc.visibilityState=v?'visible':'hidden';handlers.visibilitychange()},
    scroll:y=>{scroll=y;handlers.scroll()},click:i=>handlers.click({type:'click',target:{closest:()=>cards[i]}}),
    input:()=>handlers.pointerdown({isTrusted:true}),
    advance:n=>{time+=n;for(const [fn,end] of timers) if(end<=time){timers.delete(fn);fn()}}};
}
test('One initial pair, partial visibility, then both after scroll. No click inferred from visibility.',()=>{
  const p=page({hidden:true});
  assert.deepEqual(p.events,[]);
  p.visible(true);
  assert.equal(p.events.length,1);
  assert.equal(p.latest().first,'play');
  assert.deepEqual(p.latest().events,['seen_play']);
  p.scroll(9); assert.equal(p.events.length,1);
  p.scroll(10); p.scroll(11); p.scroll(0);
  assert.equal(p.events.length,2);
  assert.equal(p.latest().first,'play');
  assert.deepEqual(p.latest().events,['seen_play','seen_apple','both']);
  assert.equal(p.latest().source,'tiktok'); assert.equal(p.latest().browser,'tt');
  assert.equal(p.latest().device,'android');
  assert.equal(page({height:0}).latest().first,'unknown');
  assert.equal(page({height:570}).latest().first,'neither');
});
test('Zero visual viewport is unknown even if both fit the layout, and recovery is measured separately',()=>{
  const p=page({height:0});
  assert.deepEqual(p.latest().events,['empty_viewport','layout_fits']);
  p.viewport.height=800;
  p.advance(150);
  assert.equal(p.latest().first,'unknown');
  assert.ok(p.latest().events.includes('both') && p.latest().events.includes('recovered'));
  p.advance(5000);
  assert.ok(!p.latest().events.includes('unresolved'));
  const bad=page({height:0});
  bad.advance(5000);
  assert.ok(bad.latest().events.includes('unresolved') && !bad.latest().events.includes('both'));
});
test('Cumulative snapshots preserve fast clicks and count a return without changing the first choice',()=>{
  const p=page({height:800});
  p.input();p.click(0);p.click(1);p.visible(false);p.visible(true);p.advance(6000);
  assert.equal(p.latest().first,'both');
  assert.deepEqual(p.latest().events,['seen_play','seen_apple','both','input','play','hidden_after','returned']);
  assert.equal(new Set(p.events.map(e=>e.id)).size,1);
  assert.notEqual(p.latest().id,page().latest().id);
  p.advance(3600000);
  const before = p.events.length;
  p.visible(false);p.visible(true);
  assert.equal(p.events.length,before);
});
test('Visible time, source tag vs browser, no raw query values',()=>{
  const p=page({ua:'iPhone',search:'?ttclid=donotrecord'});
  p.advance(2000);p.visible(false);p.advance(50000);p.visible(true);p.advance(2999);
  assert.equal(p.events.length,1);p.advance(1);p.click(1);
  assert.deepEqual(p.latest().events,['seen_play','five_seconds','apple']);
  assert.equal(p.latest().device,'ios'); assert.equal(p.latest().source,'tt_ad');
  assert.equal(p.cards[0].href,'/download/go.php?store=play&src=tt_ad');
  assert.equal(page({search:'?utm_source=tiktok&utm_medium=paid_social'}).latest().source,'tt_ad');
  assert.equal(page({search:'?utm_source=tiktok'}).latest().source,'tagged');
  assert.equal(page({dnt:true}).cards[1].href,'/download/go.php?store=apple&src=off');
  assert.equal(p.latest().browser,'other');
  assert.ok(!JSON.stringify(p.events).includes('donotrecord'));
  assert.equal(page({search:'?utm_source=gymfeed_check&ttclid=test'}).latest().source,'test');
  assert.equal(page({ua:'Android Instagram'}).latest().source,'meta');
});
test('Tracking failure does not interrupt native store links, and DNT is respected',()=>{
  assert.doesNotThrow(()=>page({broken:true}).click(0));
  assert.deepEqual(page({dnt:true}).events,[]);
  const html=readFileSync(new URL('index.html',dir),'utf8');
  assert.match(html,/data-destination="play" href="\/download\/go\.php\?store=play"/);
  assert.match(html,/data-destination="apple" href="\/download\/go\.php\?store=apple"/);
  assert.doesNotMatch(script,/preventDefault|localStorage|document\.cookie/);
});
test('PHP counters are bounded, private and readable only with a valid report key', {timeout:15000},async t=>{
  const root=mkdtempSync(join(tmpdir(),'gymfeed-test-'));
  const web=join(root,'public_html'), data=join(root,'.gymfeed-download');
  cpSync(dir,join(web,'download'),{recursive:true});
  const server=spawn(process.env.PHP_BIN||'php',['-S','127.0.0.1:0','-t',web],{windowsHide:true});
  t.after(async()=>{if(server.pid && server.exitCode===null){server.kill();await once(server,'exit')}rmSync(root,{recursive:true,force:true})});
  const [line]=await Promise.race([once(server.stderr,'data'),once(server,'error').then(([e])=>{throw e})]);
  const origin=String(line).match(/http:\/\/127\.0\.0\.1:\d+/)[0];
  const post=(path,body,host=origin)=>fetch(origin+'/download/'+path+'.php',{method:'POST',headers:{origin:host},body});
  const record=event=>JSON.stringify({event,device:'android',source:'tiktok',day:''});
  assert.equal((await post('count',record('view'),'https://example.org')).status,403);
  assert.equal((await post('count',record('bogus'))).status,400);
  assert.equal((await post('count','x'.repeat(257))).status,413);
  assert.equal((await post('report',new URLSearchParams({key:'bad'}))).status,403);
  for (const event of ['view','view','seen_play','play']) assert.equal((await post('count',record(event))).status,204);
  const dateFile=readdirSync(data).find(x=>x.endsWith('.json'));
  assert.deepEqual(JSON.parse(readFileSync(join(data,dateFile),'utf8')),{tiktok:{android:{view:2,seen_play:1,play:1}}});
  const p=page({layout:'dual1',height:800, search:'?utm_source=tiktok'});
  p.input();p.click(0);p.visible(false);p.visible(true);
  const send=payload=>post('count',JSON.stringify(payload));
  const snap=p.latest();
  // Last request arrives first, followed by a resend and earlier partial updates.
  for(const packet of [snap,snap,...p.events]) assert.equal((await send(packet)).status,204);
  assert.equal((await send({...snap,events:['apple']})).status,400);
  assert.equal((await send({...snap,events:['bad_event']})).status,400);
  assert.equal((await send({...snap,first:'bogus'})).status,400);
  assert.equal((await send({...snap,device:'windows'})).status,400);
  assert.equal((await send({...snap,id:'bad'})).status,400);
  assert.equal((await send({...snap,raw:'ttclid'})).status,400);
  const testPage=page({layout:'dual1',search:'?utm_source=gymfeed_check',height:700});
  testPage.scroll(55);
  assert.equal((await send(testPage.latest())).status,204);
  const stateFile=join(data,'funnel-v2.json');
  const state=JSON.parse(readFileSync(stateFile,'utf8'));
  assert.ok(!JSON.stringify(state).includes(snap.id));
  const active=Object.entries(state.rows).find(([k])=>k.includes('|tagged|'));
  assert.deepEqual(active[1],{view:1,first_both:1,seen_play:1,seen_apple:1,both:1,input:1,
    play:1,hidden_after:1,returned:1});
  assert.equal(Object.keys(state.rows).length,2);
  assert.deepEqual(JSON.parse(readFileSync(join(data,dateFile),'utf8')),{tiktok:{android:{view:2,seen_play:1,play:1}}});
  const key=randomBytes(32).toString('hex');
  writeFileSync(join(data,'access.sha256'),createHash('sha256').update(key).digest('hex'));
  assert.equal((await fetch(origin+'/.gymfeed-download/'+dateFile)).status,404);
  assert.equal((await post('report',new URLSearchParams({key:'x'.repeat(64)}))).status,403);
  const go=(query,headers={},method='GET')=>fetch(origin+'/download/go.php?'+query,{headers,method,redirect:'manual'});
  const ua={'user-agent':'Android TikTok'};
  assert.equal((await go('store=https://example.org')).status,400);
  assert.equal((await go('store[]=play')).status,400);
  assert.equal((await go('store=play',ua,'POST')).status,405);
  assert.equal((await go('store=play',ua,'HEAD')).status,302);
  for(const headers of [{dnt:'1'},{'sec-gpc':'1'},{'sec-purpose':'prefetch'},{purpose:'prerender'}]) {
    assert.equal((await go('store=play&src=tt_ad',{...ua,...headers})).status,302);
  }
  assert.equal((await go('store=play&src=off',ua)).headers.get('location'),'https://play.google.com/store/apps/details?id=com.flutterflow.gymfeedofficial');
  assert.ok(!readdirSync(data).some(x=>x.startsWith('out-')));
  const ad=page({search:'?ttclid=private',height:800});
  assert.equal((await send(ad.latest())).status,204);
  const play=await go('store=play&src=tt_ad&ttclid=private&url=https://example.org',{...ua,'sec-fetch-user':'?1'});
  assert.equal(play.status,302);
  assert.match(play.headers.get('cache-control'),/no-store/);
  const url=new URL(play.headers.get('location'));
  assert.equal(url.origin+url.pathname,'https://play.google.com/store/apps/details');
  assert.equal(url.searchParams.get('id'),'com.flutterflow.gymfeedofficial');
  assert.equal(url.searchParams.get('referrer'),'utm_source=tiktok&utm_campaign=gymfeed_tiktok_ads&utm_medium=paid_social');
  assert.ok(!/private|example/.test(url.href));
  const apple=await go('store=apple',{'user-agent':'iPhone TikTok'});
  assert.equal(apple.headers.get('location'),'https://apps.apple.com/app/id6480524639');
  await go('store=play&src=test',ua);
  const report=await (await post('report',new URLSearchParams({key}))).text();
  assert.match(report, /unique_with_ad_signal/);
  assert.doesNotMatch(await (await fetch(origin+'/download/report.php')).text(), /unique_with_ad_signal|supabase\.com\/dashboard/);
  assert.ok(!report.includes(key)); assert.match(report,/"seen_play":1/);
  assert.ok(!report.includes(snap.id) && !report.includes('"recent"'));
  const js=report.match(/<script[^>]*>([\s\S]*?)<\/script>/)[1];
  new vm.Script(js);
  const model=vm.runInNewContext(js.split('function chart(')[0]+'\ncollect');
  const live=model(7,'','','','dual1');
  assert.equal(live.total.view,1);
  assert.equal(live.total.play,1);
  assert.equal(Object.keys(live.hourly).length,1);
  assert.equal(model(1,'tt','android','tt','dual1').total.first_both,1);
  assert.equal(model(1,'tt','android','other','dual1').total.view,undefined);
  assert.equal(model(1,'test','','','dual1').total.first_play,1);
  assert.equal(model(1,'test','','','dual1').total.both,1);
  assert.equal(model(1,'tt','','','legacy').total.view,2);
  const out=model(1,'tt','','','dual2').total;
  assert.equal(out.view,1);
  assert.equal(out.play,undefined);
  assert.equal(out.server_play,1);
  assert.equal(out.server_apple,1);
  assert.equal(out.server_activated,1);
  assert.equal(out.outAds,1);
  assert.equal(model(1,'tt_ad','android','tt','dual2').total.server_play,1);
  assert.equal(model(1,'test','','','dual2').total.server_play,1);
  const path=join(data,readdirSync(data).find(x=>x.startsWith('out-')));
  assert.ok(!/private|iPhone|TikTok/.test(readFileSync(path,'utf8')));
  writeFileSync(path,'invalid');
  assert.equal((await go('store=apple')).headers.get('location'),apple.headers.get('location'));
  assert.equal(readFileSync(path,'utf8'),'invalid');
});
