import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/polyphony.mjs';
import {installPolyphony} from '../web/portmusic-polyphony.mjs';
const {near,report}=suite('polyphonic score renderer');
const ref=original.KIT.procedural.musicScoreSynth.render;
let render;
installPolyphony(I,(path,fn,options)=>{
  assert.equal(path,'KIT.procedural.musicScoreSynth.render');
  assert.ok(options.partial);
  render=fn;
},path=>{
  assert.equal(path,'KIT.procedural.takeTime');
  return original.KIT.procedural.takeTime;
});
function run(f,options){
  const voices=['sine','triangle','saw','pulse','kick','hat','snare'].map((shape,i)=>({
    id:'v'+i,shape,instrument:i<4?'tone':shape,pan:i/3-1,gain:.42,duty:.29,harmonics:[[2,.14],[3,.06]]
  }));
  const tracks=voices.map((_,i)=>[{onset:0,hz:220+i*244},{time:.083,onset:.083,hz:i===1?5100:660}]);
  const calls=[];
  const score={voices,tracks,end:.1741,
    windows(v,start,end){calls.push([v.id,start,end]);return v.instrument==='tone'?null:[{start:.016,end:.06},{start:.106,end:.175}];},
    fadeEnd(t){calls.push(t);return Math.min(1,(.1741-t)*40);},
    hitLevel(w,t){calls.push(w.start);return (w.end-t)*10;},
    voiceAt(s,t,tmp){calls.push(s.hz);tmp.frequency=s.hz;tmp.phase=(s.hz*t)%1;tmp.level=t<.002?0:.72;return tmp;}
  };
  try{return {value:f(score,options),calls};}catch(e){return {error:[e.name,e.message],calls};}
}
for(const options of [{sampleRate:8000,stems:true,end:.19},{sampleRate:8000,start:.071,gain:.6},
    {start:{numerator:1,denominator:88},end:.015},{start:.3,end:.301,stems:true},{sampleRate:8000,gain:0},
    null,{start:-1},{sampleRate:4},{end:0},{gain:2},{extra:true},{stems:1},{end:1e6}]){
  const a=run(ref,options),b=run(render,options);
  if(options?.sampleRate===8000)assert.ok(a.value);
  assert.deepEqual(b.calls,a.calls);
  assert.deepEqual(b.error,a.error);
  if(a.value){near(a.value,b.value,'pcm',0);assert.deepEqual(b.value,a.value);}
}
report();
