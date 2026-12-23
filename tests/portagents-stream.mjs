import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portagents/stream.mjs';
import {installStream} from '../web/portagents.mjs';

const {near,report}=suite('inspection links and live snapshots'),W=original.KIT.world,api={};
installStream({ink(key){assert.equal(key,'portagents_stream');return I;},original(key){assert.equal(key,'KIT');return original.KIT;},
  provide(path,fn,{partial}){
    const [, ,group,key]=path.split('.');
    assert.equal(typeof W[group][key],'function');
    assert.equal(partial,['create','receiver'].includes(key));
    assert(!api[group]?.[key]);(api[group]??={})[key]=fn;
  }});
function compare(label,run){
  const expected=run(W),actual=run(api);
  assert.deepEqual(actual,expected,label);near(expected,actual,label,0);
  return actual;
}
function attempt(run){try{return {value:run()};}catch(e){return {error:[e.name,e.message]};}}
const call=(group,key,...args)=>compare(key,w=>attempt(()=>w[group][key](...args)));
const link=(key,...args)=>call('inspectionLinks',key,...args);
const live=(key,...args)=>call('liveSnapshots',key,...args);
const e={world:'a',branch:'main',id:'3.2',tick:3,version:1,kind:'hit',system:'game',payload:{x:2}};
for(const row of [null,{},e,{...e,world:'constructor'},{...e,id:'ab/c'},{...e,id:'é'},
  {...e,world:'s'.repeat(96),branch:'z'.repeat(96),id:'3'.repeat(96)}]){
  for(const visible of [false,true]){
    const {value}=link('make',row,visible);
    link('parse',value);link('identify',row,visible);
    for(const beatId of [value,null,'ink:beat:a/main/3.2','ink:public-beat:a/main/3.2','wrong'])
      link('identify',{...row,beatId},visible);
  }
}
for(const bad of [false,'','ink:beat:a/b/c','ink:beat:a/a/b/c','ink:beat:é/b/c','ink:beat:a/constructor/1','ink:public-beat:x/y/'])
  link('parse',bad);
for(const kind of [undefined,'spectator','faction','admin']){
  const visibility={kind};link('isPublic',{visibility});
  const events=[e,e,{...e,id:'xyz',tick:-1,kind:'bad/id'},null,{...e,id:'7',version:2},{...e,id:'8',tick:NaN}];
  link('references',{format:'ink-studio/world-graph-frame',events,visibility});
  link('references',{format:'ink-studio/event-log',entries:events.map((event,at)=>({at,event})),visibility});
  link('references',{format:'ink-studio/world-graph-frame',visibility,events:[e,{...e,beatId:'ink:beat:a/main/3.2'}]});
}
link('references',null);
const cursor={stream:'s',revision:1,tick:3};
const cursors=[null,undefined,1,false,{},[],cursor,{...cursor},{...cursor,other:1},{...cursor,tick:NaN},
  {...cursor,tick:-1},{...cursor,revision:1e20},{...cursor,stream:'prototype'}];
for(const a of cursors){
  live('validCursor',a);
  for(const b of cursors)live('equal',a,b);
}
const frame=(tick,events=[],branch='main')=>({format:'ink-studio/world-graph-frame',version:1,
  world:'a',branch,tick,seed:4,dt:.1,eventFrom:events.length?tick:tick+1,events,samples:{}});
const base={stream:'s',revision:0,tick:2};
const packet={format:'ink-studio/live-snapshot',kind:'live',version:1,base,cursor,state:frame(3),effects:[e]};
for(const change of [{},{version:2},{kind:'foo'},{base:null},{cursor:null},{state:null},{state:frame(4)},
  {state:{...frame(3),seed:1.2}},{state:{...frame(3),dt:0}},{state:{...frame(3),eventFrom:3}},
  {effects:[e,e]},{effects:new Array(10001)},{effects:[null]},{reason:null},{reason:'gap'},
  {kind:'snapshot',effects:[],reason:'gap'},{kind:'snapshot',effects:[],reason:'join',base:null},
  {kind:'idle',base:cursor,state:undefined,effects:undefined}])live('validPacket',{...packet,...change});
for(const change of [{payload:null},{version:0},{system:'?'},{branch:'x'},{tick:2},
  ...['00003.0001','03.0','03.00000','3.2.2','3.','3.a','2.3','003000000.0'].map(id=>({id}))])
  live('validPacket',{...packet,effects:[{...e,...change}]});
for(const arg of [undefined,{stream:''},{stream:'constructor'}])live('create',arg);
compare('publish, pull, apply and clear',w=>{
  const L=w.liveSnapshots,source=L.create({stream:'s'}),mirror=L.receiver(),other=L.create({stream:'b'});
  assert(Object.isFrozen(source)&&Object.isFrozen(mirror));
  const outputs=[source.cursor(),mirror.cursor(),attempt(()=>source.pull()),mirror.apply(null)];
  const apply=value=>{
    assert(L.validPacket(value));
    const next=mirror.apply(value);outputs.push(value,next,mirror.cursor());
    if(next.value)assert(Object.isFrozen(next.value)&&Object.isFrozen(next.value.events));
  };
  const first=source.publish(frame(2));apply(source.pull());
  outputs.push(attempt(()=>source.publish(frame(2))),attempt(()=>source.publish(frame(3,[e,e]))),source.cursor());
  const second=source.publish(frame(3,[e])),update=source.pull(first);
  assert(Object.isFrozen(update));assert.equal(update,source.pull(first));apply(update);apply(update);apply(source.pull(second));
  outputs.push(mirror.apply(null),attempt(()=>mirror.apply({})),attempt(()=>source.pull({})));
  apply({...source.pull(),cursor:{...second,revision:3},base:second,reason:'gap'});
  apply({...source.pull(),cursor:first,state:frame(2)});
  source.publish(frame(6,[],'branch'));apply(source.pull(second));
  other.publish(frame(7));apply(other.pull());apply(other.pull(mirror.cursor()));
  mirror.clear();outputs.push(mirror.cursor(),mirror.apply(null));apply(update);apply(source.pull());
  return outputs;
});
report();
