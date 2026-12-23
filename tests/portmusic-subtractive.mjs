import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/subtractive.mjs';
import {installSubtractive} from '../web/portmusic-subtractive.mjs';

const {near,report}=suite('subtractive voices');
const ref=original.KIT.procedural.musicSubtractive,api={};
installSubtractive(I,(path,fn,options)=>{
  const key=path.split('.').at(-1);
  assert.equal(options.partial,key==='articulate');
  api[key]=fn;
},path=>path.split('.').reduce((v,k)=>v[k],original));
assert.equal(Object.keys(api).length,3);
function compare(name,run){
  const a=run(ref[name]),b=run(api[name]);
  near(a,b,name,0);
  assert.deepEqual(b,a);
}
for(const step of [1,.21,.1,.075,.03,.012,0,-.3,NaN]){
  compare('sawBand',f=>{
    const read=f(step);
    return [-1.025,-.2,0,.025,.5,.6125,.99,1.001,4.5,NaN].map(read);
  });
}
const base={type:'subtractive',env:{attack:.111},filter:{env:{attack:.02,release:.3},resonance:2},pwm:{rate:3}};
for(const patch of [{},{env:null},{pwm:{depth:.05}},{filter:{env:{release:.2}}},{env:{attack:.04},filter:{bypass:true}}])
  compare('articulate',f=>f(base,patch));
for(const patch of [{},base,{filter:{bypass:true},pwm:{depth:.31}},{pulse:0,saw:0},{sub:0,saw:1,pulse:1,filter:{resonance:12}}]){
  for(const frequency of [440,2500,4400]){
    compare('compile',f=>{
      const voice=f(patch),calls=[];
      const note={frequency,fromFrequency:frequency*.9,velocity:.88,play:{glide:.09,bend:22,vibrato:38,brightness:.7},
        expression:{pitchMax:1.09,pitchTime(t){calls.push(t);return t*1.02;}}};
      const body=voice.prepare(note,8000,.01);
      const print=offset=>Array.from({length:144},(_,i)=>body.signal((i+offset)/8000));
      return [body.duration,print(0),body.extendGate(.03),print(144),calls];
    });
  }
}
for(const patch of [{bad:1},{pulseWidth:.04,pwm:{depth:.2}},{filter:null},{filter:{env:5}},{filter:{cutoff:3}}]){
  compare('compile',f=>{try{f(patch);assert.fail();}catch(e){assert.equal(e.name,'RangeError');return e.message;}});
}
report();
