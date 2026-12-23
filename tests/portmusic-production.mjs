import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/production.mjs';
import {installProduction} from '../web/portmusic-production.mjs';
const {near,report}=suite('production strips, room and offline mix');
const read=path=>path.split('.').reduce((v,k)=>v[k],original);
const entries=new Map(),P=original.KIT.procedural.musicProduction;
installProduction(I,(path,fn,options)=>{entries.set(path,fn);assert.ok(options.partial);},path=>{
  assert.ok(!/\.(renderCompiled|scoreStrip|renderSessionSource|mapGroove)$/.test(path));return read(path);
});
assert.equal(entries.size,10);
const source={arrangement:{score:{tempoMap:{tempo:600,beatsPerBar:2},harmonies:{C:{root:'C4',quality:'unison'}}},
  motifs:{hook:{length:1,events:[{beat:0,duration:.5},{beat:.625,duration:.3,degree:2}]}},
  parts:{lead:{role:'lead',material:'hook'},bass:{role:'bass',material:{sustain:true}}},sections:[{id:'one',bars:1,harmony:'C'}]},
  patches:{synth:{type:'fm',grain:.2},low:{type:'analog'}},room:{size:.35,gain:-3},
  tracks:{lead:{patch:'synth',gain:8,send:.4,pan:-.3,duck:{from:'bass'}},bass:{patch:'low',pan:.3,send:.8,gain:5}}};
const score=P.compile(source),w={startTime:.002,endTime:.127,fadeSeconds:.015};
const cue={perTrack:{lead:{room:[{...w,send:[.5,.1]}],level:[{...w,gainDb:-4}],depth:[{...w,cutoffHz:880,send:.8}],
  cuts:[{startTime:.021,endTime:.029}],eq:[{...w,hz:710,gainDb:1.4,q:.86}]}},roomCuts:[{startTime:.034,endTime:.05}]};
const automated={...score,cue,tracks:{...score.tracks,lead:{...score.tracks.lead,
  echo:{delay:.01,damping:.4,wow:.4,flutter:.3,width:.8,feedback:.6,send:.3},
  gestures:[{time:0,endTime:.125,amount:.7,mixers:{cutoff:[[0,340],[.1,1800]],gain:[[0,0],[.125,-4]],
    pan:[[0,.3],[.1,-.8]],echo:[[0,.1],[.08,.55]]}}]}}};
const attempt=f=>{try{return {value:f()};}catch(e){return {error:[e.name,e.message]};}};
for(const [path,fn] of entries){
  function compare(run,ok=true){
    const a=attempt(()=>run(read(path))),b=attempt(()=>run(fn));
    if(ok)assert.equal(a.error,undefined);
    assert.deepEqual(b.error,a.error,path);
    near(a,b,path,0);assert.deepEqual(b,a,path);
    return b.value;
  }
  switch(path.split('.').at(-1)){
    case 'scoreStrip':
      for(const s of [score,automated])compare(f=>{
        const lane=f(s,'lead',8000,{layer:.68,withEcho:true}),values=[],out=[];
        const tick=i=>{lane.tick(Math.sin(i),Math.cos(i),i,out);values.push([...out]);};
        for(let i=0;i<190;i++)tick(i);
        const snap=lane.snapshot();
        for(let i=190;i<410;i++)tick(i);
        lane.restore(snap);lane.resetClock();
        lane.tick(.5,-.6,312,out,.045,{time:.038,velocity:.55});
        return {values,out,snap,final:lane.snapshot(),room:lane.roomAutomation,echo:lane.echoAutomation};
      });
      break;
    case 'renderCompiled':
      for(const s of [score,automated])for(const options of [{sampleRate:8000,stems:true},
        {start:{numerator:1,denominator:50},end:.156,tail:.01,layers:{lead:.3},sampleRate:8000}]){
        compare(f=>{
          const calls=[];
          const output=f(s,options,false,.15,(...args)=>calls.push(args));
          assert.ok(calls.length);
          return {output,calls};
        });
      }
      for(const options of [{bad:1},null,{layers:{unknown:1}},{tail:-1},{sampleRate:1},{start:1},{end:1e-9}])
        compare(f=>f(score,options),false);
      break;
    case 'renderSessionSource':
      const session=compare(f=>f(automated,'lead',8000));
      assert.ok(session.roomLevel&&session.echoLevel);
      compare(f=>f(score,'bass',8000));
      break;
    case 'render':
      compare(f=>f(source,{}, {sampleRate:8000,end:.04,stems:true}));
      compare(f=>f(null),false);
      break;
    case 'mapGroove':{
      const template={format:'ink-studio/performance-groove',version:1,id:'push',step:.25,length:1,
        lanes:{late:[{slot:0,offset:.05,accent:.64,length:.19}]}};
      const map={template,tracks:{lead:{lane:'late'}}};
      const value=compare(f=>f(source,map));
      assert.ok(value.report.tracks.lead.moved);
      compare(f=>f(source,{...map,anchors:[0,1]}));
      compare(f=>f(source,{}),false);
      break;
    }
  }
}
report();
