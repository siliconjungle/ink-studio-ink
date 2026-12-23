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
report();
