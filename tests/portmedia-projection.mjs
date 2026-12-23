import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/projection.mjs';
import {install} from '../web/portmedia.mjs';
const {near,report}=suite('mediaGraph.projection');
const graph=original.KIT.procedural.mediaGraph;
let project;
install({ink(name){assert.ok(['portmedia_core','portmedia_projection'].includes(name));return I;},
  load(path){
    assert.ok(['musicHarmony.midi','musicHarmony.scaleSteps','musicMotif.motif'].includes(path.slice('KIT.procedural.'.length)),path);
    return path.split('.').reduce((v,k)=>v[k],original);
  },original:path=>assert.fail(path),
  provide(path,fn,{partial}){
    if(path!=='KIT.procedural.mediaGraph.timbreComposition.project')return;
    assert.equal(partial,true);
    project=fn;
  }});
function compare(profile,settings){
  let expected;
  try{expected=graph.timbreComposition.project(profile,settings);}
  catch(e){
    assert.throws(()=>project(profile,settings),{name:e.name,message:e.message});
    return;
  }
  const actual=project(profile,settings);
  near(expected,actual,'project',0);
  assert.deepEqual(actual,expected);
  assert.equal(actual.source,profile.source);
  assert.ok(Object.isFrozen(actual));
  return actual;
}
const input={sampleRate:8000,channels:1,samples:Array.from({length:8800},(_,i)=>Math.sin(i*(i<4400?.23:.32))*.44)};
const profile=graph.timbreComposition.extract(input);
assert.ok(compare(profile).motifs.contour);
for(const settings of [{scale:'minor',tonic:'D3',grid:.125,bend:false},{scale:[0,4,7],beats:5.5},{intervalScale:.75},
  {grid:3,beats:.25},{tailBeats:.5},{beats:0},{scale:'nope'},{minNoteMs:2}])compare(profile,settings);
for(const count of [0,1,2,3,64,100]){
  const pitchTrack=Array.from({length:count},(_,i)=>({sample:i*80,midi:60+(i%5)*2,confidence:.85}));
  compare({...profile,pitchTrack},{minNoteMs:4,beats:8});
}
compare(null);
compare({...profile,tail:{}});
report();
