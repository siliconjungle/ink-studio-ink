import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/routes.mjs';
import {installRoutes} from '../web/portmusic-routes.mjs';
const {near,report}=suite('adaptive phrase routing');
const api={},ref=original.KIT.procedural.musicPhraseRoutes;
installRoutes(I,(path,fn,options)=>{
  const k=path.split('.').at(-1);
  assert.equal(options.partial,k!=='onset');api[k]=fn;
},p=>p.split('.').reduce((v,k)=>v[k],original));
assert.equal(Object.keys(api).length,4);
const same=(a,b,k)=>{near(a,b,k,0);assert.deepEqual(b,a);return b;};
const attempt=f=>{try{return f();}catch(e){return [e.name,e.message];}};
for(const value of [undefined,null,1,{},['x',undefined],{z:[{c:1,a:null}],a:3},
  {'':0,'a':1,'a\x00':2,'aA':3,'a🚀':4,'a\uffff':5,'😀':6,'\ud800':7,'2':8,'10':9},123n])
  same(attempt(()=>ref.signature(value)),attempt(()=>api.signature(value)),'signature');
for(const start of [0,undefined,null,-1,false,{},NaN]){
  const note={start,time:4};
  assert.ok(Object.is(ref.onset(note),api.onset(note)));
}
const score=(end,tempoMap)=>({end,arrangement:{score:{tempoMap},sections:[{id:'a',bar:0,bars:3}]},
  events:{lead:[{time:2,velocity:1},{time:3,start:1,velocity:1,gate:.2},{time:.8,velocity:0},{time:1,velocity:1,gate:0}],
    kick:[{time:1,velocity:1}]},tracks:{lead:{mix:{gain:1},play:{prepare(n,rate,gate){assert.equal(rate,48000);return {duration:gate??0};}}},
    kick:{mix:{gain:1},external:true}}});
const scores={A:score(4,{a:1,b:2}),B:score(4,{b:2,a:1}),C:score(4,{a:2}),D:score(5)};
for(const b of Object.values(scores))same(ref.sharesGrid(scores.A,b),api.sharesGrid(scores.A,b),'grid');
const segments={intro:{source:'A',start:0,end:2},verse:{source:'B',start:1,end:2}};
const route={id:'v1',source:'B',when:{via:['intro','verse'],rule:'loop',heard:[{phrase:'intro',min:2},{phrase:'v1',max:1}]}};
const alt={id:'v2',source:'A',when:{heard:[{phrase:'v1'}]}};
const raw={routes:{intro:[route,alt]},listen:{intro:['lead']}};
const create=(mod,config,live)=>mod.create(config,segments,k=>scores[k],100,live);
for(const config of [null,{routes:{x:[]}},{listen:{intro:['bad']}},{listen:{intro:['lead','lead']}},
  ...[{source:'C'},{id:'intro'},{when:{via:['bad']}},{when:{heard:[{phrase:'bad'}]}},
    {when:{heard:[{phrase:'intro',min:2,max:1}]}}].map(p=>({routes:{intro:[{...route,...p}]}}))])
  same(attempt(()=>create(ref,config)),attempt(()=>create(api,config)),'invalid');
for(const live of [false,true]){
  const a=create(ref,raw,live),b=create(api,raw,live);
  const call=(k,...args)=>same(a[k](...args),b[k](...args),k);
  for(const name of ['intro','verse','other']){
    call('tracks',name);call('repeats',name);call('choose',name,0,'A',[],undefined,'start');
  }
  const clip={kind:'segment',gain:1,phrase:'intro',segment:'intro',source:'A',from:0,to:2,at:0,layers:{}};
  for(const patch of [{kind:'transition'},{gain:0},{layers:{lead:0}},{from:1e-7},{to:1.99},{at:99},
    {at:98.000000001},{from:1e-9},{segment:'verse',from:1,source:'B',phrase:'verse',layers:{lead:0}}]){
    call('remember',{...clip,...patch});call('counts');
  }
  const selected=new Set();
  for(let i=0;i<96;i++){
    const via=i%3?['verse','intro','verse']:['verse'];
    const result=call('choose','intro',i,'A',via,i%2?'loop':'other','revisit');
    selected.add(result.phrase);via.pop();
    if(i%2)call('heardPhrase',result.phrase,'intro',result.source,i);
    else call('remember',{...clip,at:i,...result});
    call('counts');
    if(i%24===0)call('report');
  }
  assert.deepEqual([...selected],['intro','v1','v2']);
  assert.equal(call('report').decisions.length,live?64:97);
}
report();
