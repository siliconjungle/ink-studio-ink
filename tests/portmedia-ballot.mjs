import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/ballot.mjs';
import {install} from '../web/portmedia.mjs';
import {ballotPaths} from '../web/portmedia-ballot.mjs';

const {report,near}=suite('mediaGraph.ballot');
const P=original.KIT.procedural,graph=P.mediaGraph;
const names=[...ballotPaths,'operations.music%2ErecordPerformanceBallot.run','operations.music%2ErecordListeningRound.run'];
const ports=new Map(),tested=new Set();
install({ink(name){assert.ok(['portmedia_core','portmedia_ballot'].includes(name));return I;},
  original:path=>assert.fail(path),load:path=>assert.fail(path),
  provide(path,fn,{partial}){
    const key=path.slice('KIT.procedural.mediaGraph.'.length);
    if(!names.includes(key))return;
    assert.equal(partial,false);
    ports.set(key,fn);
  }});
function compare(index,...args){
  const name=names[index],before=name.split('.').reduce((o,k)=>o[k.replace('%2E','.')],graph);
  const after=ports.get(name);
  let expected;
  try{expected=before(...structuredClone(args));}
  catch(e){
    if(!tested.has(index))throw e;
    assert.throws(()=>after(...args),{name:e.name,message:e.message},name);
    return;
  }
  const actual=after(...args);
  assert.deepEqual(actual,expected);
  near(expected,actual,name,0);
  assert.equal(Object.isFrozen(actual),Object.isFrozen(expected));
  tested.add(index);
  return actual;
}
const R=P.musicCritiqueReferences,session={id:'lead'};
const stamp=x=>'ballot-'+[undefined,0x9e3779b9].map(seed=>(P.data.hash(JSON.stringify(x),seed)>>>0).toString(36)).join('-');
for(const round of [false,true]){
  const kind=round?'ink-studio/listening-round-ballot':'ink-studio/performance-ballot';
  const labels=round?['a','b']:['a','b','c','d'],questions=round?['identity','groove','replay']:['identity','replay'];
  const stages=round?['reference','lead']:['current','source','performance','arrangement'];
  const info={format:kind,version:1,id:'test',labels,sampleRate:8000,
    questions:questions.map(id=>({id,frames:3,sequence:[{range:[0,3]}]}))};
  const map={},clips={};
  for(const q of questions){
    map[q]={};
    clips[q]={};
    for(const [i,label] of labels.entries()){
      const samples=Float64Array.from([0,-1,1,-1e-12,i*.13,.4]);
      clips[q][label]={sampleRate:8000,channels:2,samples};
      map[q][label]={stage:stages[i],change:'A different rhythm',audioHash:R.excerptHash(samples),
        sessionHash:stamp(['session',stages[i],session])};
    }
  }
  const token=stamp([info,map]),ballot={format:kind+'-key',version:1,test:{...info,token},map};
  const body={format:'ink-studio/listening-round-key',version:1,series:'demo',parent:null,assets:stamp([]),stages,ballot};
  const key=round?{...body,seal:stamp(body)}:ballot;
  const vote={token,listener:'user',answers:{identity:{choices:['b','a'],reason:'  Even phrasing  '}}};
  const saved=compare(+round,key,vote,clips);
  assert.ok(Object.isFrozen(saved.answers.identity));
  compare(round?5:4,{key,token,ballot:{...vote,token:round?'ignore':token},audio:clips});
  compare(+round,key,{...vote,token:'wrong'},clips);
  compare(+round,key,{...vote,answers:{}},clips);
  if(round){
    compare(2,key,vote,clips,session,{question:'identity',candidate:'lead'});
    compare(2,key,vote,clips,{},{question:'identity',candidate:'lead'});
    const cases=[{id:'a',kind:'preference',criterion:'identity',channels:2,sampleRate:8000,
      excerptHashes:Object.values(saved.excerpts.identity)}];
    const left=compare(1,key,{...vote,answers:{identity:{choices:['a'],reason:'Clear'}}},clips);
    const right=compare(1,key,{...vote,listener:'second',answers:{identity:{choices:['b'],reason:'Bright'}}},clips);
    assert.deepEqual(compare(3,{cases},[saved,left,right]),{a:['right']});
    compare(3,{cases},[saved,saved,right]);
    compare(3,{cases},[{...saved,seal:''}]);
  }
  clips.identity.a.samples[0]=.75;
  compare(+round,key,vote,clips);
}
assert.equal(tested.size,6);
report();
