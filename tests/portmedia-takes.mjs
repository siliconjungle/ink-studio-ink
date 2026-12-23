import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/takes.mjs';
import {installEvaluation} from '../web/portmedia-evaluation.mjs';

const {near,report}=suite('mediaGraph.takes');
const ports=new Map(),calls=[];
let live=false,takes;
const summary={count:7};
installEvaluation({ink(name){assert.equal(name,'portmedia_takes');return I;},
  register(path,fn,partial){
    assert.equal(partial,true);
    ports.set(path.split('%2E')[1].split('.')[0],fn);
  },
  load(path){
    if(live)return path.split('.').reduce((x,k)=>x[k],original);
    return (...args)=>{calls.push([path,...args]);return {takes,report:summary};};
  }});
const input={source:1,variants:2,session:3,assets:4,options:5};
const specs=[
  ['audition','Composer.audition',1,2,5],
  ['auditionProduction','Production.audition',1,2,4,5],
  ['reviewProducer','Production.reviewProducer',1,3,4,5]
];
for(takes of [[],['one','two','one','__proto__','constructor',''].map((id,i)=>({
  id,production:{seed:i},report:{index:i},audio:i===2?null:{samples:[i]},value:i?{pcm:[i]}:undefined,
  stems:{kick:i},focus:[i],extra:i
}))]){
  const index=(field,rows=takes)=>Object.fromEntries(rows.map(t=>[t.id,t[field]]));
  const expected={
    audition:{value:takes.map(({audio,...fields})=>fields),audio:index('audio',takes.filter(t=>t.audio)),report:summary},
    auditionProduction:{value:takes.map(({id,production,report})=>({id,production,report})),audio:index('value'),stems:index('stems'),report:summary},
    reviewProducer:{value:summary,report:summary,audio:index('value'),focus:index('focus')}
  };
  for(const [name,service,...args] of specs){
    calls.length=0;
    const actual=ports.get(name)(input);
    assert.deepEqual(calls,[['KIT.procedural.music'+service,...args]]);
    near(expected[name],actual,name,0);
    assert.deepEqual(actual,expected[name]);
    assert.equal(actual.report,summary);
    for(const key of Object.keys(actual.audio))assert.equal(actual.audio[key],expected[name].audio[key]);
    if(name==='reviewProducer')assert.equal(actual.value,summary);
  }
}
live=true;
for(const [name] of specs){
  const run=original.KIT.procedural.mediaGraph.operations['music.'+name].run;
  const bad={source:null,variants:[],assets:{},session:null};
  let expected;
  try{expected=run(bad);}
  catch(e){
    assert.throws(()=>ports.get(name)(bad),{name:e.name,message:e.message});
    continue;
  }
  assert.deepEqual(ports.get(name)(bad),expected);
}
// Exercise actual renders through both service families, including audio
// omission and production stem preservation.
const arrangement={score:{harmonies:{c:{root:60,notes:[60]}}},
  motifs:{pulse:{length:1,events:[{id:'n',beat:0,duration:.5,degree:0,velocity:.8}]}},
  parts:{lead:{role:'lead',material:'pulse'}},sections:[{id:'main',bars:1,harmony:'c'}]};
const production={arrangement,patches:{glass:original.KIT.procedural.musicProduction.instrumentPresets['glass-reed']},
  tracks:{lead:{patch:'glass'}}};
for(const [name,source,options] of [['audition',arrangement,{audio:false}],['audition',arrangement,{audio:true}],
  ['auditionProduction',production,{}]]){
  const args={source,assets:{},variants:[{id:'base'}],options:{...options,sampleRate:8000,end:.1}};
  const expected=original.KIT.procedural.mediaGraph.operations['music.'+name].run(args);
  const actual=ports.get(name)(args);
  near(expected,actual,name,0);
  assert.deepEqual(actual,expected);
}
const brief={section:'main',goal:'Check the lead against the reference take.',strategies:[]};
const session=original.KIT.procedural.musicProduction.planProducer(production,brief,{});
const review={source:production,session,assets:{},options:{sampleRate:8000,end:.1}};
const reference=original.KIT.procedural.mediaGraph.operations['music.reviewProducer'].run(review);
const actual=ports.get('reviewProducer')(review);
near(reference,actual,'reviewProducer',0);
assert.deepEqual(actual,reference);
assert.equal(actual.value,actual.report);
report();
