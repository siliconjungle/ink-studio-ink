import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as scheduler} from '../build/portfield/scheduler.mjs';
import {installScheduler} from '../web/portfield-scheduler.mjs';
const {near,report}=suite('portfield-scheduler');
const ref=original.KIT.procedural.chunks.createScheduler;
let create;
installScheduler({ink:()=>scheduler,provide:(k,f)=>{create=f;}});
const flush=async()=>{for(let i=0;i<12;i++)await Promise.resolve();};
async function run(create){
  const calls=[],events=[];
  let revision=1,gate=false;
  const s=create({budgetBytes:9,concurrency:2,startsPerFrame:2,
    describe(key){
      calls.push('describe '+key);
      if(key==='missing')return null;
      if(key==='invalid')return {};
      return {revision:key==='b'?revision:0,bytes:key==='a'?5:4};
    },
    canStart:key=>key!=='blocked'||gate,
    load({key,revision}){calls.push('load '+key);if(key==='bad')throw Error('failure');return key+revision;},
    sizeOf:value=>value.startsWith('over')?9:3,
    release:value=>calls.push('release '+value)
  });
  const watch=()=>events.push([s.stats(),s.snapshot(),['a','b','c','bad','invalid','missing','blocked','over'].map(k=>s.status(k).state)]);
  const a=s.interest('primary'),b=s.interest('secondary',{priority:3});
  a.update(['b','a','missing','invalid','b',{key:'c',priority:-1}]);
  b.update(['c','blocked']);
  await flush();watch();
  gate=true;s.advance();await flush();watch();
  const loaded=await b.ready();events.push(loaded);
  await assert.rejects(a.ready({keys:['missing']}),/unavailable/);
  b.close();s.advance();await flush();watch();
  revision='v2';s.refresh();s.advance();await flush();watch();
  a.update(['bad','over']);s.advance();await flush();watch();
  await assert.rejects(a.ready({keys:['bad']}),/failure/);
  s.refresh();s.advance();await flush();watch();
  const ac=new AbortController();
  const waiting=a.ready({signal:ac.signal});ac.abort();assert.equal(await waiting,null);
  s.dispose();watch();
  assert.throws(()=>s.advance(),/disposed/);
  return {events,calls};
}
async function interrupted(create){
  let done;
  const events=[];
  const s=create({budgetBytes:4,describe:()=>({revision:1,bytes:4}),load:({key},{signal})=>{
    signal.addEventListener('abort',()=>events.push('cancel '+key));
    return key==='old'?new Promise(resolve=>{done=resolve;}):key;
  },release:v=>events.push('release '+v)});
  const a=s.interest('x');a.update(['old']);
  const pending=a.ready();await flush();
  a.update(['new']);await flush();assert.equal(await pending,null);
  events.push(s.stats(),s.status('new'));done('old');await flush();
  events.push(await a.ready(),s.snapshot(),s.stats());
  s.dispose();return events;
}
for(const check of [run,interrupted])near(await check(ref),await check(create));
report();
