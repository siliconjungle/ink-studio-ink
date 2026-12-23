import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/synth.mjs';
import {installSynth} from '../web/portmusic-synth.mjs';

const {near,report}=suite('music synth');
const entries=new Map();
installSynth(I,(path,fn)=>entries.set(path,fn));
assert.equal(entries.size,7);
const checked=new Set();
function compare(key,run){
  const path=key.startsWith('KIT.')?key:'KIT.procedural.music'+key;
  const expected=run(path.split('.').reduce((o,k)=>o[k],original));
  const actual=run(entries.get(path));
  near(expected,actual,path,0);
  assert.deepEqual(actual,expected,path);
  checked.add(path);
}
for(const path of ['KIT.music.score.waveform','Score.waveform'])
  for(const wave of ['sine','saw','triangle','pulse','square',undefined])
    for(const phase of [-2,-.25,0,.1,.5,.75,2.3,NaN,Infinity])
      compare(path,f=>[f(wave,phase),f(wave,phase,.5)]);
for(const time of [-.1,0,.01,.02,.11,.2,.21,.4,1,100]){
  compare('Instruments.level',f=>[.01,.2,1].map(gate=>f({attack:.01,decay:.15,sustain:.55,release:.2},time,gate)));
  for(const play of [{},{bend:-200},{vibrato:45,glide:.1,bend:99}]){
    compare('Instruments.phase',f=>{
      const calls=[];
      const note={frequency:440,play,fromFrequency:330,expression:{pitchTime(t){calls.push(t);return t*.9;}}};
      return [f(note,time),f({frequency:220,play},time),calls];
    });
  }
}
const zones=[{low:1,high:60,velocity:[0,.5]},{low:1,high:60,velocity:[.5,1]},
  {low:10,high:80,velocity:[.2,.9],articulation:'slide'}];
for(const midi of [0,1,10,60,61,81])for(const v of [0,.2,.5,.9,1,1.1])for(const a of ['slide','mute',undefined])
  compare('Instruments.zoneFor',f=>{
    const hit=f(zones,midi,v,a);
    assert.ok(hit===undefined||zones.includes(hit));
    return hit;
  });
for(const mode of ['lowpass','highpass','bandpass','other'])for(const rate of [8000,44100,48000])
  compare('Subtractive.filterState',f=>{
    const step=f(rate,mode,.8);
    return Array.from({length:80},(_,i)=>step(Math.sin(i*.1),i<40?440:1200,i%4?undefined:.4));
  });
for(const span of [0,.5,2,13])
  compare('NoteExpression.duration',f=>{
    const calls=[];
    return [f(null,span),f(x=>{calls.push(x);return x*x;},span),calls];
  });
assert.equal(checked.size,entries.size);
report();
