import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsky/weather.mjs';
import {installClimate} from '../web/portsky.mjs';

const {near,report}=suite('sky weather');
const load=path=>path.split('.').reduce((o,k)=>o[k],original);
const actual={};
installClimate({ink:name=>{assert.equal(name,'portsky_weather');return I;},load,provide(path,fn){
  assert.equal(typeof load(path),'function',path);
  actual[path.split('.').at(-1)]=fn;
}});
assert.equal(Object.keys(actual).length,5);
const ref={...original.EnvironmentFrame,bind:original.KIT.weather.bind,compile:original.KIT.weather.tracks.compile};
for(const name of Object.keys(actual))assert.equal(actual[name].length,ref[name].length,name);
function compare(name,run){near(run(ref[name]),run(actual[name]),name,0);}
function failure(name,...args){
  assert.throws(()=>ref[name](...args),e=>{
    assert.throws(()=>actual[name](...args),{name:e.name,message:e.message});
    return true;
  });
}
const sky={defaults:{rain:.1,windX:2,windZ:-1,windGust:.55,fogDensity:.2,snowfall:.5,surfaceWetness:.25},
  profiles:{storm:{rain:2,windX:-1,windZ:4,windGust:2,fogDensity:1.5,snowfall:1,surfaceWetness:.7}}};
const transition={profile:'storm',duration:2};
const weatherTracks={rules:[{id:'one',trigger:{cue:'fog'},transition,repeat:true},
  {id:'two',trigger:{cue:'rain'},transition}],cues:[[1,'rain'],[1,'fog'],[3,'fog']]};
compare('compile',f=>{
  const p=f(sky,weatherTracks);
  const a=p.step(undefined,{time:.2,cues:['fog']}),b=p.step(a,{time:2,cues:['rain','fog'],timeline:[[.8,'fog']]}),
    c=p.step(b,{time:4,events:[{kind:'cue',cue:'fog'}]});
  assert.equal(p.validate(c,4),c);
  assert.throws(()=>p.step(c,{time:1}));
  return [a,b,c,p.transitions(c),p.sceneState(),p.sceneTransitions([[.4,'rain']]),f(false,weatherTracks)];
});
failure('compile',sky,{rules:[{id:'no'}]});
compare('timeline',f=>[{}, {skyEnvironment:false},{skyTime:2.5},{skyTransitions:[{...transition,at:.75}]}].map(options=>{
  const {clock,...data}=f({skyEnvironment:sky,weatherTracks},options,1.47,{cadence:{scene:12,environment:5}},original.KIT.weather.tracks,true);
  return [data,clock?.transitions];
}));
failure('timeline',{}, {skyTransitions:[]},0);
const route=[{at:0,xz:[0,0],ease:'smooth'},{at:2,xz:[3,0]},{at:4,xz:[0,0]}];
const descriptor={rainFull:3,snowFull:2,fronts:[{id:'wave',profile:'storm',radius:[4,3],loop:true,route}],fogVolumes:['a']};
function frameData(w,t){
  const fog=w.fogGain({id:'a'});
  return [w.rainGain,w.snowGain,w.rainAt(t,1,2),w.rainHere?.(0,1),w.snowHere?.(-1,0),
    w.windAt?.(t),w.gustAt?.(t),w.gustHere?.(t,1,0),w.windHere?.(t,1,1,[1,1]),w.surface?.(1,1),
    typeof fog==='number'?fog:[fog.step,fog.sample(1,1)],w.fogGain({id:'b'})];
}
const clock=original.SkyEnvironment.compile(sky);
const times=[-1,0,.35,1.9,2,3.4,4,5.5];
compare('bind',f=>{
  const b=f(sky,descriptor),force=b.forcing((x,z,t,state,input)=>({x,z,t,state,local:input.wind}));
  return [f(sky,false),f(sky).sample(0),...times.map(t=>[b.sample(t),b.inspect(t,1,1),b.sample(t,-1,2),
    force(1,1,t,4),frameData(b.frame(t),t),b.surfaceAt(t),b.surfaceCheckpoint()])];
});
failure('bind',sky,{rainFull:0});
failure('bind',sky,{channels:{rain:'missing'}});
failure('bind',sky,{fronts:[{id:'x',route:[]}]});
compare('opticalWeather',f=>[f({}, {}, {}),f({}, {},{clock}),...[true,false].map(enabled=>frameData(
  f({weatherBinding:descriptor},{},{clock,environment:clock.frame(1),skyTime:1},enabled),1))]);
failure('opticalWeather',{weatherBinding:{unknown:true}},{},{clock});
const wind=[2,-3];
const weather=ref.bind(sky,descriptor).frame(1);
for(const options of [{},{wind},{windField:true},{windField:{gust:{amplitude:.31,period:1.7,phase:.3},velocity:wind}},
  {windField:{shelter:{occluder:(x,y,z,d,t)=>t>3}}},{windField:{shelter:{occluder:Object.assign(()=>false,{hitDistance:()=>1.1})}}}]){
  compare('wind',f=>{
    const state=f({},options,{weather,skyTime:1,exposure:{wind:x=>x>0?.25:.9}});
    const {flow}=state;
    return [state.wind,state.airAt(1,.2,1),state.airAt(1,.2,1,2),state.windAt?.(2),flow.open(),flow.inspect(1,.1,1,2),
      flow.travel(1,0,1,0,1.2),flow.xyz(0,0,0,.1),flow.cloudTravel(.8,-.2),flow.frame(.7).windOffset(1,.2,1)];
  });
}
compare('wind',f=>f({}, {},{skyTime:1}).airAt(1,2,3));
failure('wind',{}, {wind:[21,0]},{skyTime:0});
failure('wind',{}, {windField:{gust:{period:0}}},{skyTime:0});
compare('bind',f=>{
  const p=f(sky,{surface:{width:3,height:3,cell:.5,step:.1}});
  const first=p.surfaceAt(.23).sample(.25,.25),checkpoint=p.surfaceCheckpoint();
  const second=p.frame(.45).surface(.25,.25);
  const rewind=p.surfaceAt(.1).sample(.25,.25);
  p.restoreSurface(checkpoint);
  assert.throws(()=>p.restoreSurface({tick:-1}));
  return [first,second,rewind,p.frame(.45).surface(.25,.25)];
});
report();
