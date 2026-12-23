import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/mix.mjs';
import {install} from '../web/portmedia.mjs';
import {auditionPaths} from '../web/portmedia-audition.mjs';
import {mixPaths} from '../web/portmedia-mix.mjs';

const {near,report}=suite('mediaGraph.mix');
const paths=[...mixPaths,...auditionPaths,'timbreComposition.plan','timbreComposition.audition'];
const base='KIT.procedural.mediaGraph.',ports=new Map(),tested=new Set();
const lookup=path=>path.split('.').reduce((o,k)=>o[k.replace('%2E','.')],original);
const reference='operations.music%2EatmosphereReference.run';
const full=new Set([reference,'atmosphere.reference']);
let active;
install({ink(name){assert.ok(['portmedia_core','portmedia_mix'].includes(name));return I;},
  original(path){assert.fail('Unexpected original '+path);},
  load(path){
    assert.ok(!full.has(active)&&!path.includes('.operations.')&&!paths.includes(path.slice(base.length)),path);
    const fn=lookup(path);
    assert.equal(typeof fn,'function');
    return fn;
  },
  provide(path,fn,{partial}){
    const name=path.slice(base.length);
    if(!paths.includes(name)&&name!==reference)return;
    assert.equal(partial,!full.has(name));
    ports.set(name,fn);
  }
});
function compare(name,...args){
  active=/^(audio|music)\./.test(name)?'operations.'+name.replace('.','%2E')+'.run':name;
  const before=lookup(base+active),after=ports.get(active);
  assert.equal(after.length,before.length,active);
  tested.add(active);
  let expected;
  try{expected=before(...args);}
  catch(e){
    assert.throws(()=>after(...args),{name:e.name,message:e.message},name);
    return;
  }
  const actual=after(...args);
  near(expected,actual,name,0);
  assert.deepEqual(actual,expected);
  return actual;
}
const dry={sampleRate:8000,channels:1,samples:Float64Array.from({length:18050},(_,i)=>Math.sin(i*.15))};
const assets={tone:{...dry,samples:dry.samples.slice(0,2048)}};
const performance={events:{lead:[{time:.45,gate:.1}]},arrangement:{score:{tempoMap:{tempo:115}}}};
const source=compare('atmosphere.reference',dry,performance);
assert.equal(source.events,performance.events);
assert.equal(source.map,performance.arrangement.score.tempoMap);
compare('music.atmosphereReference',{score:dry,performance:performance.events});
compare('atmosphere.reference',dry,null);
const settings={layers:[{id:'wind',kind:'bed',assets:['tone'],trimDb:11,perspective:{far:{gainDb:0}}},
  {id:'rain',kind:'call',assets:['tone'],spacing:.45,avoid:['lead']}]};
const plan=original.KIT.procedural.mediaGraph.atmosphere.plan(source,assets,settings);
const render=compare('atmosphere.render',plan,dry,assets,{stems:true});
assert.ok(render.report.headroom<1);
const stereo={...dry,channels:2,samples:Array.from(dry.samples).flatMap(x=>[x,-x])};
assert.ok(compare('music.renderAtmosphere',{source:plan,score:stereo,assets}));
const options={variants:[{id:'original'},{id:'dry',muted:true},{id:'quiet',layers:{wind:{trimDb:-10}}}],
  range:{from:{samples:35},to:.24},levels:{gapSeconds:0}};
assert.ok(compare('atmosphere.audition',source,dry,assets,settings,options));
assert.ok(compare('music.auditionAtmosphere',{source,score:dry,assets,settings,options}));
compare('atmosphere.render',plan,dry,assets,{stems:3});
compare('atmosphere.render',plan,assets.tone,assets);
compare('atmosphere.audition',source,dry,assets,settings,{...options,range:{from:9}});
const zone={id:'line',low:'C4',high:62,takes:['tone'],root:60};
assert.ok(compare('sampleInstrument.build',assets,{zones:[zone]}));
assert.ok(compare('audio.buildSampleInstrument',{assets,source:{zones:[{...zone,root:null,shape:{pitchCents:10}}]}}));
for(const row of [{...zone,high:119},{...zone,takes:[]},{...zone,root:12},{...zone,low:70},{...zone,shape:{duration:8}}])
  compare('sampleInstrument.build',assets,{zones:[row]});
for(const questions of [[],[{id:'a'},{id:'b',plan:false}],null])
  compare('music.prioritizeListeningQuestions',{source:{},questions,plan:{},memory:{},options:{},assets:{}});
for(const worldEvents of [[],[{}],undefined])
  compare('music.renderTransitions',{sources:{},timeline:{},worldEvents,options:{world:{events:[{id:'a'}]}}});
assert.deepEqual(I.plans([0,3,4,0],1),[1,3,4,1]);
assert.deepEqual(I.events([5,4],[7,2]),[5,4,7,2]);
const graph=original.KIT.procedural.mediaGraph;
const fit=graph.instrumentFit.fit(assets.tone,{root:60});
assert.ok(compare('instrumentFit.audition',fit.value,fit.assets,{sampleRate:8000},fit.reference));
assert.ok(compare('instrumentFit.audition',fit.value,fit.assets,{sampleRate:8000,candidates:['synth'],levelMatch:'shared'}));
compare('instrumentFit.audition',fit.value,fit.assets,{cases:[]});
const arrangement={score:{harmonies:{c:{root:60,notes:[60]}}},
  motifs:{pulse:{length:1,events:[{id:'n',beat:0,duration:.5,degree:0,velocity:.8}]}},
  parts:{lead:{role:'lead',material:'pulse'}},sections:[{id:'main',bars:1,harmony:'c'}]};
const production={arrangement,patches:{glass:original.KIT.procedural.musicProduction.instrumentPresets['glass-reed']},
  tracks:{lead:{patch:'glass'}}};
const orchestration={placements:[{section:'main',transpose:2,level:.67}],takes:[{id:'test',contour:{part:'lead',level:1.1}}]};
const gesture=compare('timbreComposition.plan',assets.tone,production,orchestration);
assert.ok(gesture);
assert.ok(compare('timbreComposition.plan',assets.tone,production,{...orchestration,sampleRate:8000,tailSeconds:.2,
  profile:gesture.profile,takes:[{id:'other',tail:{part:'lead',material:'source'}}]}));
assert.ok(compare('timbreComposition.audition',assets.tone,production,orchestration,{},{sampleRate:8000,end:.12}));
compare('timbreComposition.plan',assets.tone,production,{...orchestration,takes:[]});
const motif=graph.sampleMotif.plan(assets.tone,dry,{range:{from:.1,to:2}});
for(const key of ['raw','lead','accent','texture'])assert.ok(compare('sampleMotif.render',motif,assets.tone,dry,key));
compare('sampleMotif.render',motif,assets.tone,dry,'bad');
assert.ok(compare('sampleMotif.audition',motif,assets.tone,dry,{roles:['score','raw','texture']}));
compare('sampleMotif.audition',motif,assets.tone,dry,{roles:['score','score']});
const instrument={format:'ink-studio/session-instrument',version:1,id:'keys',
  patch:{type:'zoned',instruments:{main:{type:'sample',zones:[{samples:['tone'],root:60}]}},
    zones:[{instrument:'main',articulation:'tap',low:0,high:127,velocity:[0,1]}]},
  coverage:[{articulation:'tap',key:60,low:0,high:127,velocity:.5,band:[0,1],status:'recorded'}]};
assert.ok(compare('instrumentSession.audition',instrument,assets,{sampleRate:8000}));
assert.ok(compare('audio.auditionInstrumentSession',{instrument,assets,options:{sampleRate:8000,cases:[
  {id:'k',key:60,articulation:'tap',velocity:.7,gate:.1},{id:'l',key:65,articulation:'tap',velocity:.5}]}}));
compare('instrumentSession.audition',instrument,assets,{cases:[]});
compare('instrumentSession.audition',instrument,assets,{limit:25});
assert.deepEqual(tested,new Set([...paths,reference]));
report();
