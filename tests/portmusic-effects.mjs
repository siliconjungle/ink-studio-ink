import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/effects.mjs';
import {installEffects} from '../web/portmusic-effects.mjs';

const {near,report}=suite('music effects');
const entries=new Map();
installEffects(I,(path,fn)=>entries.set(path,fn));
assert.equal(entries.size,7);
const rows=[{startTime:.5,endTime:.8,hz:20000,gainDb:3,q:.8,fadeSeconds:.1},
  {startTime:1,endTime:1.5,hz:1000,gainDb:0},{startTime:2,endTime:3,hz:700,gainDb:-3,fadeFrom:2.1,fadeTo:2.8,fadeSeconds:.25}];
const times=[0,.15,.3,.499999999,.5,.6,.79,.799999999,1,1.5,1.6,1.7,1.99,2,2.1,2.5,2.79,3,.25];
for(const [path,fn] of entries){
  const ref=path.split('.').reduce((v,k)=>v[k],original);
  const check=(expected,actual)=>{
    near(expected,actual,path,0);
    assert.deepEqual(actual,expected,path);
  };
  const placements=[{start:0,end:1,time:0,endTime:.5,amount:.7,gesture:'call',
    curves:{gate:[[0,.5],[1,1.5]],delay:[[0,.1],[1,-.1]],accent:[[.1,1.5],[.8,.8]],brightness:[[0,.2],[1,.6]],
      legato:[[0,false],[.3,true]],articulation:[[0,'soft'],[.8,'loud']]},mixers:{pan:[[0,-1],[.5,1]],gain:[[0,1],[.25,.55]]}},
    {start:1.5,end:2,time:.9,endTime:1.4,amount:.4,gesture:'response',curves:{articulation:[[0,'off']]},
      mixers:{echo:[[.9,.2],[1,.5]],cutoff:[[.9,400],[1.2,1280]]}}];
  if(path.endsWith('.perform')){
    const base={delay:.1,glide:.2};
    for(const t of [-1,0,.1,.3,.45,.8,.9999999995,1,1.5,2]){
      const expected=ref(placements,t,base,.5),actual=fn(placements,t,base,.5);
      check(expected,actual);
      assert.equal(actual.play===base,expected.play===base);
    }
  }else if(path.endsWith('.automate')){
    check(ref([],{},48000),fn([],{},48000));
    const run=build=>{
      const f=build(placements,{gain:0,pan:.2,echo:0,cutoff:1000,extra:1},44100);
      const prior=f(0),saved=f.snapshot(),result=[saved];
      for(const t of [.1,.2,.4,.5,.9,1.05,1.2,1.5,.2]){
        const value=f(t);
        assert.equal(prior,value);
        result.push({...value});
        if(t===1.05)f.restore(saved);
      }
      return result;
    };
    check(run(ref),run(fn));
  }else if(path.endsWith('.cursor')){
    check(ref([]),fn([]));
    const a=ref(rows),b=fn(rows);
    for(const t of times)assert.equal(a(t),b(t));
    const live=[{startTime:0,endTime:1},{startTime:1,endTime:2}];
    const left=ref(live),right=fn(live);
    assert.equal(left(.2),right(.2));
    live[0].endTime=.3;
    live[1].startTime=.4;
    assert.equal(left(.5),right(.5));
  }else if(path.endsWith('.equalizer')){
    check(ref([],48000),fn([],48000));
    function test(build){
      const eq=build(rows,12000),result=[eq.snapshot()];
      let saved;
      for(const [i,time] of times.entries()){
        const pair=eq.tick(Math.sin(i),.25-i*.03,i,time);
        result.push(pair?.slice()??null,eq.snapshot());
        if(i===4)saved=eq.snapshot();
        if(i===13)eq.reset();
      }
      eq.restore(saved);
      result.push(eq.tick(.1,.2,15,.65),eq.snapshot());
      return result;
    }
    check(test(ref),test(fn));
  }else{
    const echo=path.endsWith('.tapeEcho');
    if(echo)check(ref(null,44100),fn(null,44100));
    function run(build){
      const spec=echo?{delay:.01,damping:.4,wow:.4,flutter:.3,width:.8,feedback:.6}:
        {size:.08,gain:.65,decay:.7,damping:.3};
      const effect=build(spec,8000),results=[effect.snapshot()];
      let saved,prior;
      for(let i=0;i<409;i++){
        const l=Math.sin(i*.034),r=Math.cos(i*.12);
        const pair=echo?effect(i,l,r,.65):effect(l,r,i===313);
        if(prior)assert.equal(pair,prior);
        prior=pair;
        results.push(pair.slice());
        if(i===198)saved=effect.snapshot();
        if(i===367)effect.restore(saved);
      }
      results.push(saved,effect.snapshot());
      return results;
    }
    check(run(ref),run(fn));
  }
}
report();
