import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmedia/music.mjs';
import {install} from '../web/portmedia.mjs';

const {near,report,random}=suite('mediaGraph.music');
const prefix='KIT.procedural.mediaGraph.operations.music%2E',ports=new Map(),tested=new Set();
install({
  ink(name){
    if(name==='portmedia_core')return {};
    assert.equal(name,'portmedia_music');
    return I;
  },
  original(path){assert.fail('Unexpected service '+path);},
  provide(path,run,{partial}){
    if(!path.startsWith(prefix)||!/^(fifths|scale|scaleChord|scaleMap|quantizePitch|interval|roughness)\.run$/.test(path.slice(prefix.length)))return;
    assert.ok(path.endsWith('.run')&&!ports.has(path));
    assert.equal(partial,false);
    ports.set(path.slice(prefix.length,-4),run);
  }
});
function compare(name,args){
  const before=original.KIT.procedural.mediaGraph.operations['music.'+name],after=ports.get(name);
  assert.equal(typeof after,'function');
  tested.add(name);
  let expected;
  try{expected=before.run(args);}
  catch(e){
    assert.throws(()=>after(args),{name:e.name,message:e.message},name);
    return;
  }
  const actual=after(args);
  near(expected,actual,name,0);
  assert.deepStrictEqual(actual,expected,name);
  for(const key of Object.keys(actual))if(key!=='value')assert.equal(actual[key],actual.value[key]);
  return actual;
}
for(const from of ['C','F♯','Bb','g♭3','B#','Cb',0,127]){
  for(const to of ['C','D','F#','B',70])assert.ok(compare('fifths',{from,to}));
}
for(const from of ['H','C♭♭',128,null])compare('fifths',{from,to:'C'});
const modes=[undefined,'dorian','phrygian','lydian','mixolydian','minor','locrian','harmonicMinor','melodicMinor',
  'majorPentatonic','minorPentatonic','wholeTone','chromatic','naturalMinor',[0],[0,1,7,11]];
for(const mode of modes){
  const scale=compare('scale',{root:'C4',options:{mode}});
  assert.notEqual(scale.value.steps,mode);
  scale.steps[0]=42;
  assert.equal(compare('scale',{root:36,options:{mode}}).steps[0],0);
  for(const [degree,size,inversion] of [[1,3,0],[2,4,1],[4,5,4],[7,2,1],[1,1,0]]){
    compare('scaleChord',{root:'C#1',degree,options:{mode,size,inversion}});
  }
  for(const rounding of ['nearest','floor','ceil']){
    const options={mode,rounding};
    for(const value of [-1,0,1/12,.5,11/12,1,2,random()])compare('scaleMap',{value,options});
    for(const value of [0,.1,11.5,46.1,60,61,126.99,127,random()*127])
      compare('quantizePitch',{value,root:'F♯4',options});
  }
}
for(const mode of ['nope',[],[1],[0,1,1],[0,12],[0,NaN],[0,,3],null]){
  for(const name of ['scale','scaleChord','scaleMap','quantizePitch'])compare(name,{root:60,value:.5,options:{mode}});
}
for(const name of ports.keys())compare(name,{});
for(const root of ['C','C-2','F#9',127,60.1,NaN]){
  compare('scale',{root,options:{}});
  compare('scaleChord',{root,options:{}});
}
for(const options of [{size:0},{size:9},{inversion:3},{size:2,inversion:-1}])compare('scaleChord',{root:50,options});
for(const value of [NaN,Infinity,20,-2])for(const name of ['scaleMap','quantizePitch'])compare(name,{value,root:60,options:{rounding:'bad'}});
for(const [a,b] of [[440,660],[330,220],[440,440],[1e-6,1e6],[880,876.9],[0,10],[NaN,1]]){
  for(const maxTerm of [2,12,32,1])compare('interval',{a,b,options:{maxTerm}});
}
for(let i=0;i<32;i++)assert.ok(compare('interval',{a:1+random()*1000,b:1+random()*1000}));
for(const spectra of [[],[[]],[[[440,1]],[[440,1]]],[[[220,1],[440,.4]],[[223,1],[440,.2]],[[890,0]]],
  [[[1,0]],[[1e6,4]]],[[[100,33]]],[[[NaN,1]]],[[[]]],new Array(17)]){
  compare('roughness',{spectra});
}
for(let i=0;i<8;i++){
  const spectra=Array.from({length:4},()=>Array.from({length:5},()=>[50+random()*600,random()]));
  assert.ok(compare('roughness',{spectra}));
}
assert.equal(ports.size,7);
assert.deepEqual(tested,new Set(ports.keys()));
report();
