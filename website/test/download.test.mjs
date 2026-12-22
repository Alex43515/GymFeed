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
  assert.match(html, /<html lang="en">/);
  for (const ua of ['Android TikTok', 'iPhone', 'desktop']) {
    const links = [...html.matchAll(/data-destination="(\w+)" href="https:[^"]+"/g)].map(m => m[1]);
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
function page({hidden=false, dnt=false, broken=false, ua='Android TikTok', search=''}={}) {
  const events=[], handlers={}, timers=new Map();
  let time=0, scroll=0;
  const listen=(k,fn)=>handlers[k]=fn;
  const cards=['apple','play'].map((destination,i)=>({
    dataset:{destination},querySelector:()=>({getBoundingClientRect:()=>({top:517+i*208-scroll,bottom:547+i*208-scroll,height:30,left:46,right:180})})
  }));
  const doc={visibilityState:hidden?'hidden':'visible',referrer:'',querySelectorAll:()=>cards,addEventListener:listen};
  vm.runInNewContext(script,{
    document:doc,navigator:{userAgent:ua,doNotTrack:dnt?'1':'0',sendBeacon:(url,s)=>{
      if (broken) throw Error();
      assert.equal(url,'/download/count.php'); events.push(JSON.parse(s)); return true;
    }},location:{search},URL,URLSearchParams,window:{},innerHeight:740,innerWidth:390,performance:{now:()=>time},
    addEventListener:listen, setTimeout:(fn,ms)=>{timers.set(fn,time+ms);return fn}, clearTimeout:fn=>timers.delete(fn)
  });
  return {events,names:()=>events.map(x=>x.event),visible:v=>{doc.visibilityState=v?'visible':'hidden';handlers.visibilitychange()},
    scroll:y=>{scroll=y;handlers.scroll()},click:i=>handlers.click({type:'click',target:{closest:()=>cards[i]}}),
    advance:n=>{time+=n;for(const [fn,end] of timers) if(end<=time){timers.delete(fn);fn()}}};
}
test('Hidden loads, partial visibility, return visits and double taps',()=>{
  const p=page({hidden:true});
  assert.deepEqual(p.names(),[]);
  p.visible(true);
  assert.deepEqual(p.names(),['view','seen_apple']);
  p.scroll(14); assert.deepEqual(p.names(),['view','seen_apple']); p.scroll(15); p.scroll(16);
  p.click(1); p.click(1); p.visible(false); p.visible(true); p.click(0); p.advance(6000);
  assert.deepEqual(p.names(),['view','seen_apple','seen_play','play']);
  assert.equal(p.events[0].source,'tiktok'); assert.equal(p.events[0].device,'android');
});
test('Only visible time counts. Raw query values do not leave the page',()=>{
  const p=page({ua:'iPhone',search:'?ttclid=donotrecord'});
  p.advance(2000);p.visible(false);p.advance(50000);p.visible(true);p.advance(2999);
  assert.equal(p.events.length,2);p.advance(1);p.click(0);
  assert.deepEqual(p.names(),['view','seen_apple','five_seconds','apple']);
  assert.equal(p.events[0].device,'ios'); assert.equal(p.events[0].source,'tagged');
  assert.ok(!JSON.stringify(p.events).includes('donotrecord'));
});
test('Tracking failure does not interrupt native store links, and DNT is respected',()=>{
  assert.doesNotThrow(()=>page({broken:true}).click(0));
  assert.deepEqual(page({dnt:true}).names(),[]);
  const html=readFileSync(new URL('index.html',dir),'utf8');
  assert.match(html,/data-destination="play" href="https:\/\/play.google.com/);
  assert.match(html,/data-destination="apple" href="https:\/\/apps.apple.com/);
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
  const key=randomBytes(32).toString('hex');
  writeFileSync(join(data,'access.sha256'),createHash('sha256').update(key).digest('hex'));
  assert.equal((await fetch(origin+'/.gymfeed-download/'+dateFile)).status,404);
  assert.equal((await post('report',new URLSearchParams({key:'x'.repeat(64)}))).status,403);
  const report=await (await post('report',new URLSearchParams({key}))).text();
  assert.ok(!report.includes(key)); assert.match(report,/"seen_play":1/);
  new vm.Script(report.match(/<script[^>]*>([\s\S]*?)<\/script>/)[1]);
});
