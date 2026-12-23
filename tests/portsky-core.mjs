import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsky/core.mjs';
import {installCore as install} from '../web/portsky.mjs';

const {near,report,vec}=suite('sky');
const load=path=>path.split('.').reduce((obj,k)=>obj[k],original);
const paths=new Map(),tested=new Set(),partial=new Set();
install({ink:name=>{assert.equal(name,'portsky_core');return I;},load,provide(path,fn,options){
  if(options?.partial)partial.add(path);
  assert.equal(typeof load(path),'function',path);
  assert(!paths.has(path));
  paths.set(path,fn);
}});
function pair(path,run,...args){
  const fn=paths.get(path);
  assert.equal(load(path).length,fn.length,path);
  let expected;
  try{expected=run(load(path),...args);}
  catch(e){
    if(e instanceof assert.AssertionError)throw e;
    assert.throws(()=>run(fn,...args),{name:e.name,message:e.message},path);
    return;
  }
  near(expected,run(fn,...args),path,0);
  tested.add(path);
}
const check=(path,...args)=>pair(path,f=>f(...args));
for(const prefix of ['KIT.clouds','CloudField']){
  for(const args of [[],[true],[false,true,{cloudShadowStrength:0}],[{direction:[1,2,3]},{softness:1000}],
    [{strength:1.01}],[{direction:[0,0,0]}],[{direction:[1]}],[{foo:0}],[null]])
    check(prefix+'.shadowSettings',...args);
}
const sky='SkyEnvironment.';
for(const args of [[],[true],[false,true,{aerialStart:1e6}],[{density:.27},{contrast:.4}],[{start:Infinity}],
  [true,{density:0}],[{contrast:1}],[{xxx:1}],[{density:65}],[true,false]])
  check(sky+'aerial',...args);
for(const distance of [-2,0,5,100,Infinity,NaN])check(sky+'airTransmission',{density:.07,contrast:.2},distance);
const base=original.SkyEnvironment.compile({sky:{}}).frame(0).sky;
for(const s of [null,base])for(const celestial of [null,{}, {visible:true},{replacesSun:true},
  {visible:true,replacesSun:true,sun:{direction:[1,0,0],gain:.2}}]){
  check(sky+'withCelestials',s,celestial,[1,0,1]);
  assert.equal(paths.get(sky+'withCelestials')(s,null),s);
}
for(const name of ['shade','scattering']){
  for(const ray of [[0,-1,0],[0,0,1],[1,0,0],[0,1,0],base.sun,...Array.from({length:30},()=>vec())]){
    check(sky+name,base,ray);
    for(const axis of ['azimuth','elevation','sunlight'])pair(sky+name,f=>{
      const calls=[],out=new Float32Array(3);
      const s={...base,bands:t=>t*.9,splats:[{direction:[0,0,1],right:[1,0,0],up:[0,1,0],size:[.4,.7],opacity:.5,color:[.3,.8,.7]}],
        paletteRamp:{axis,start:.4,span:1.4,strength:.8,sample(t,o){calls.push(t);o.set([t,1,0]);}},
        paletteField:{source:axis,low:.1,strength:.45,apply(t,input,o,w){calls.push([t,w,input===o]);o[2]=t;}},
        celestial:{replacesSun:true,shade(r,o){calls.push(r===ray);o[1]=1;return o;}}};
      return [f(s,ray,out)===out,out,calls];
    });
  }
}
const events=[{id:'strike',cue:'hit',at:[0,0,3],attack:0,duration:2,color:'#ff0011'},
  {id:'near',time:0,at:[1,0,2],radius:5,falloff:1.7},{id:'silent',time:0,intensity:0,at:[0,0,0]}];
const source={events,cues:[[-1,'hit']]};
for(const path of ['Lightning.compile','Lightning.settings','KIT.weather.lightning']){
  for(const args of [[source],[source,true],...(path.endsWith('settings')?[[source,false],[false,source]]:[])]){
    pair(path,f=>{
      const p=f(...args);
      if(!p)return null;
      assert.equal(f(p),p);
      assert(Object.isFrozen(p)&&Object.isFrozen(p.markers)&&Object.isFrozen(p.markers[0].at));
      return [p.markers,p.eventsBetween(-1,0),p.eventsBetween(0,-1),...[-2,-1,0,.028,.14,.35,.99,1].map(t=>{
        const frame=p.frame(t);
        if(!frame)return null;
        const out=new Float64Array([.2,.5,1]);
        return [frame.step,frame.light(0,0,3),frame.light(99,1,1),frame.light(0,1,1,[0,0,-1]),
          frame.sky([0,0,0],[0,0,1],out)===out,out,frame.sky([1,0,4],[0,0,1],[0,0,0])];
      })];
    });
  }
  for(const bad of [{},{events:[{}]},{events:[events[0]]},{events:[events[1],events[1]]},
    {...source,cues:[[0,'hit'],[1,'hit']]},{events:[{...events[1],attack:1}]}])check(path,bad);
  pair(path,f=>f(source).frame(NaN));
  pair(path,f=>f(source).eventsBetween(1,Infinity));
}
const depth='KIT.atmosphere.depthBands.';
const raw=[{id:'Mist',depth:[1,8],height:[0,5],heightFeather:[0,1],texture:{velocity:[1,2,3],windInfluence:.5}},
  {id:'flat',depth:[0,2],feather:0},{id:'off',depth:[1,3],density:0}];
for(const args of [[],[raw],[raw,false],[raw,true],[[raw[0],raw[0]]],[[{id:'x',depth:[3,1]}]],
  [[{id:'x',depth:[0,1],feather:.51}]],[[{id:'x',depth:[0,1],color:2}],true,[0]]])check(depth+'settings',...args);
const bands=load(depth+'settings')(raw);
check(depth+'frame',[],{});
check(depth+'frame',bands,{origin:[0,1,2],forward:[0,0,0]});
for(const opts of [undefined,{seed:37,time:-.4}])pair(depth+'frame',f=>f(bands,{origin:[1,2,3],forward:[1,.3,2]},opts).map(b=>{
  const {sample,...data}=b.depthBand;
  return {...b,depthBand:data,samples:sample&&[0,4,5,7,12].flatMap(z=>[{}, {wind:[1,3]}, {windOffset:()=>[-1,2]}].map(o=>sample(1,4.7,z,o)))};
}));
const keys=[{at:0,azimuth:3.1,elevation:0},{at:1,azimuth:-3.1,elevation:.3,ease:'linear'},
  {at:2,azimuth:.1,elevation:.8,ease:'hold'}];
const tracks={primarySun:'sun',bodies:[
  {id:'sun',kind:'sun',keys,period:4,glow:.8,radius:.12},
  {id:'moon',kind:'moon',keys,period:4,phase:-.3,roll:.1,glow:.15,azimuthMode:'unwrapped'},
  {id:'mask',kind:'eclipse',target:'sun',keys:keys.map(k=>({...k,azimuth:k.azimuth+.07})),radius:.08},
  {id:'star',kind:'star',keys,softness:0,start:1,end:2}
]};
for(const path of ['CelestialTracks.compile','CelestialTracks.settings']){
  for(const bad of [{},{bodies:[{}]},{bodies:[tracks.bodies[2]]},{bodies:[],primarySun:'x'},
    {bodies:[{...tracks.bodies[0],period:1}]}])check(path,bad);
  if(path.endsWith('settings'))check(path,tracks,false);
  pair(path,f=>f(tracks).frame(Infinity));
  for(const args of [[tracks],[tracks,true],[{bodies:[]}],...(path.endsWith('settings')?[[false,tracks]]:[])]){
    pair(path,f=>{
      const program=f(...args);
      assert.equal(f(program),program);
      return [-1,0,.04,.5,1,1.7,2,3,4,5,1e9].map(t=>{
        const frame=program.frame(t,true);
        const {tracks:report,visible,replacesSun,sun,primarySun}=frame;
        const rays=[[0,-1,0],[0,0,1],...report.map(b=>b.direction)];
        return [report,visible,replacesSun,sun,primarySun,frame.body('mask'),frame.body('missing'),
          rays.map(ray=>{
            const out=[.1,.2,.3];
            return [frame.shade(ray),frame.shade(ray,out)===out,out];
          })];
      });
    });
  }
}
for(const options of [undefined,{kind:'rain',n:6,wind:[1,.5],seed:-5},{kind:'rain',profile:true,n:5},
  {kind:'leaf',n:12,cols:[0,1,2],rad:2,ground:x=>x>0?8:1},{kind:'snow',worldSpace:true,profile:true,n:3},
  {kind:'rain',worldSpace:true,n:7,box:[1,2,3,4]},{worldSpace:true,speed:-2},{n:-2},{n:3,ground:()=>8}]){
  pair('KIT.weather.fall',f=>{
    const calls=[];
    const b={P:[1,2,3,4],count:()=>calls.length+12};
    for(const name of ['disc','stick','describePrecipitation'])b[name]=(...args)=>calls.push([name,...args]);
    return [f(b,options),calls];
  });
}
for(const kind of ['snow','rain','leaf'])pair('KIT.weather.fall',f=>{
  const calls=[],fail=Error('ground callback stopped');
  let query=0;
  const B={P:[2,3,4,5],count:()=>0,disc:(...args)=>calls.push(['disc',...args]),stick:(...args)=>calls.push(['stick',...args])};
  assert.throws(()=>f(B,{kind,seed:9,n:12,ground(x,z){
    calls.push(['ground',x,z]);
    if(++query===7)throw fail;
    return query%3?0:9;
  }}),e=>e===fail);
  return calls;
});
const atmosphere='KIT.atmosphere.';
const min=[-1,-2,-3],max=[3,2,1],bounds={min,max},field={bounds,sample:()=>1};
const shape={fog:{bottom:-2,top:3},sphere:{at:min,radius:1},box:bounds,shaft:{from:min,to:max,radius:.5},
  field:{field,ramp:[0,1]},shaped:{source:field}};
const optical={reflection:.3,scattering:.75,absorption:.2,scatteringColor:'#ffaa00'};
for(const [name,opts] of Object.entries(shape)){
  const path=atmosphere+name;
  for(const arg of [undefined,opts,{...opts,optical,lit:true,id:'Mist',tags:['a'],mediumKind:'fog'},
      {...opts,near:1,far:1},{...opts,lit:true,anisotropy:1},{...opts,density:-1}])check(path,arg);
}
for(const [name,arg] of Object.entries({fog:{top:1,bottom:2},sphere:{at:min,radius:0},box:{min,max:min},
  shaft:{from:min,to:min},field:{field,step:101},shaped:{source:{type:'none'}}}))check(atmosphere+name,arg);
const list=Object.entries(shape).slice(0,5).map(([type,v])=>({type,...v,optical}));
check(atmosphere+'prepare',list,[0xff0011,0x001122]);
check(atmosphere+'prepare',list,[1,2],()=>rgb=>rgb.map(x=>x*.5),v=>v.type==='fog'?0:1.2);
check(atmosphere+'prepare',[{type:'unknown'}]);
check(atmosphere+'prepare',[{type:'fog',color:[-1,.3,2]}]);
const stops=[{at:.1,color:'#100000'},{at:.75,color:[.5,.6,.7]}],edge={width:.2,color:'#ffffff'};
const controls={type:'bands',stops,edge};
const domains={depth:[-1,5]};
for(const def of [undefined,false,{}, {field:controls,domain:[0,0]},{source:'x'}, {field:{type:'bands',stops:[]}}])
  check('AtmospherePalette.compile',def,domains);
for(const def of [controls,{type:'spectrum',steps:4},{...controls,animation:{keys:[{time:0},{time:2}]}}])
  pair('AtmospherePalette.compile',f=>{
    const p=f({field:def,strength:.4},domains);
    assert(Object.isFrozen(p));
    return [p,p.frame?.(.5)].filter(Boolean).map(b=>[b.stops,b.source,b.low,b.span,b.strength,
      ...[-2,-1,.2,1,4,8,NaN].map(t=>{
        const rgb=[.2,.3,.4],out=new Float32Array(3);
        return [b.apply(t,rgb,out,.5)===out,out,b.apply(t,rgb),b.sampleUnit(t)?.slice()];
      })]);
  });
pair(atmosphere+'prepare',f=>{
  const [v]=f([{type:'field',field,bands:{stops,edge},optical,paletteField:{field:controls}}]);
  return [v.bands.palette,v.bands.sample(.2),v.paletteField.apply(4,[0,0,0])];
});
const exposure='KIT.weather.exposure';
check(exposure,{zones:[{min,max:min}]});
for(const zones of [[],[bounds],[{...bounds,id:'shelter',fade:0},{min:[0,0,0],max:[4,4,4],rain:.3,fog:0}]]){
  pair(exposure,f=>{
    const p=f({zones});
    assert.equal(f(p),p);
    return [[0,0,0],[3,2,1],[1,.1,.1],[-5,0,0]].map(x=>[p.sample(...x),p.inspect(...x),
      p.rainBlocked?.(x,max),p.rainBlocked?.(x,[-8,0,0]),...[ [1,0,0],[.2,.4,.7],[0,0,0] ].map(d=>p.fogDistance?.(x,d,0,10))]);
  });
}
const occ=atmosphere+'occluder';
check(occ,()=>0,{safety:0});
pair(occ,f=>{
  const calls=[],sdf=(x,y,z)=>{calls.push([x,y,z]);return 1-x;};
  const hit=f(sdf);
  return [hit.field===sdf,hit(0,1,2,[1,0,0],5),hit.hitDistance(0,1,2,[1,0,0],5),
    hit.hitDistance(0,0,0,[-1,0,0],.2),calls];
});
check(atmosphere+'history',{weight:1});
for(const frames of [undefined,3])pair(atmosphere+'history',f=>{
  const history=f(),stats={historyPixels:0,historyFrames:0};
  const samples=[0,.05,.1,.12,.2,.5].map((t,i)=>{
    if(i===4)history.clear();
    const color=new Float32Array([t,.3,.1,.4,1-t,1,0,.5]);
    const out=history.filter(color,[Infinity,i*.02],t,'a',{frames,stats,owners:[1,i>2?2:1],boundaries:[i===3,0]});
    return [out===color,out];
  });
  return [samples,stats];
});
const socket={entity:'hero',socket:'arm',dir:[1,2,3]},emit=atmosphere+'emitters.';
for(const rotation of [null,[1,2,1,0,1,0,1,0,0]])check(emit+'entityPose',{frame:t=>({point:t.dir,rotation})},socket);
check(emit+'entityPose',null,socket);
pair(emit+'history',f=>{
  const p=f([socket],2),values=[p.has(socket),p.has({}),p.at(socket,0)];
  for(const t of [0,1,1,2,5,0]){
    p.capture(t,()=>({p:[t,t*2,3],dir:[t,1,0]}));
    values.push(p.at(socket,t-.5),p.at(socket,t),p.at(socket,0),p.at({},t));
  }
  return values;
});
pair(emit+'history',f=>f([socket],1).capture(0,()=>({p:min,dir:[0,0,0]})));
const environment=sky+'compile';
const config={
  defaults:{aerialStart:10},
  profiles:{dawn:{sunAzimuth:6.1,overcast:.8,zenith:'#ff5533'},day:{sunAzimuth:.2,overcast:0,zenith:'#5577ff'}},
  sequences:{cycle:{duration:4,keys:[{at:0,profile:'dawn'},{at:2,profile:'day',ease:'linear'}]}},
  tracks:[{id:'weather',sequence:'cycle',speed:1.5,offset:.2}],
  transitions:[{at:1,duration:3,profile:'day'},{at:2,duration:1,profile:'dawn',ease:'linear'}],
  sky:{splats:[{id:'star',at:[.1,.2],size:[.1,.3],gain:'overcast',tint:'zenith'}]}
};
for(const value of [null,{sky:{splats:[{}]}},{tracks:[{}]},{transitions:[{at:0,duration:1,profile:'bad'}]},
  {defaults:{sunSize:.5}},{defaults:{sunColor:0}}])check(environment,value);
for(const value of [undefined,config,{sky:false},{...config,sequences:{cycle:{...config.sequences.cycle,loop:false}}}]){
  pair(environment,f=>{
    const clock=f(value);
    assert.equal(f(clock),clock);
    return [-1,0,.2,1,1.25,2,2.7,3,8].map(t=>[clock.inspect(t),clock.frame(t),clock.sample(t)]);
  });
}
pair(environment,f=>{
  const clock=f(config);
  const interrupted=clock.interrupt({at:2.5,duration:1,profile:'day'});
  return [clock.profile('day'),interrupted.inspect(3,{weather:'dawn'}),clock.withTransitions(false).frame(3),clock.transitions];
});
pair(environment,f=>f(config).sample(0,{invalid:true}));
pair(environment,f=>f(config).sample(Infinity));
pair(environment,f=>{
  const clock=f({sky:{paletteField:{field:controls},paletteRamp:{ramp:{type:'spectrum'}}}});
  const s=clock.frame(1).sky;
  return [s.paletteField.strength,s.paletteRamp.strength,original.SkyEnvironment.shade(s,[0,.4,.7])];
});
const zones=[{type:'box',bounds,affects:'fog',feather:.2},{type:'sphere',at:t=>[t,0,0],radius:1,retain:.2},
  {type:'sdf',bounds,field:(x,y,z,t)=>y-t,affects:'cloud'},{type:'path',points:[min,max],radius:.5}];
const cuts=atmosphere+'cutouts';
for(const value of [null,{zones:[null]},{zones:[{type:'sphere',radius:0}]},{zones:[{type:'bad'}]}])check(cuts,value);
for(const group of [[],zones.slice(0,3),zones]){
  pair(cuts,f=>{
    const p=f({zones:group});
    assert.equal(f(p),p);
    return [0,.5].map(t=>{
      const frame=p.frame(t);
      return [[0,0,0],[1.05,0,0],[3,0,0],[-4,0,0],[2,2,2]].map(o=>[frame.inspect(...o),
        ...[frame.fog,frame.cloud].map(c=>{
          const ray=c?.ray(o,[1,0,0],0,10);
          return [c?.gain(...o),ray?.distance(0,10),ray?.distance(1,4,(a,b)=>(b-a)*.75),ray?.distance(4,4)];
        })]);
    });
  });
}
const trace=atmosphere+'trace';
const media=load(atmosphere+'prepare')([...list.slice(0,4).map(({optical,...v})=>v),
  {type:'fog',density:.4,depthBand:{axis:[0,0,1],low:0,high:5,step:.1}}]);
for(const direction of [[1,0,0],[0,1,0],[0,0,1],[0,.6,.8],...Array.from({length:20},()=>vec())]){
  for(const opts of [{},{fogScale:0},{start:.5,fogScale:.7,extinctionOnly:true},{rayBounds:{ranges:[[1,5,media[1]]]}}]){
    pair(trace,f=>{
      const counters={traces:0,boundsTests:0,boundsCacheHits:0,analyticSegments:0};
      const out=new Float32Array(4);
      return [f(media,[0,0,0],direction,10,out,{...opts,counters})===out,out,counters];
    });
  }
  check(trace,media,[0,0,0],direction,Infinity);
}
check(trace,[],min,max,10);
for(const result of [Array,Float32Array,Float64Array]){
  pair(trace,f=>{
    const ranges=Array.from({length:31},(_,i)=>[i%4,5+i%3,media[i%3]]);
    const counters={traces:0,boundsCacheHits:0,analyticSegments:0};
    return [f(media,min,max,20,new result(4),{rayBounds:{ranges},counters}),counters];
  });
}
check(trace,load(atmosphere+'prepare')([{type:'field',field}]),[0,0,0],[0,0,1],5,undefined,{});
for(const s of [null,undefined,{}, {paletteField:{reflections:false},sun:[1,2,3]}, {paletteField:{reflections:true}}]){
  pair(sky+'forReflection',f=>{const result=f(s);return [result,result===s];});
}
const lighting=atmosphere+'lighting';
check(lighting);
check(lighting,{sun:{direction:[1,2,3],color:0},points:[{at:[1,0,1],color:[1.1,.4,-1]}],
  spots:[{direction:[0,0,1],at:min,color:'#ff12ab',surfaceIntensity:.2}]},[0xf345ab]);
check(lighting,{point:{at:min,color:'#aabbcc'}},[],{localLights:false});
check(lighting,{sun:{direction:[1,0,0],color:'bad'}});
assert.deepEqual(tested,new Set(paths.keys()));
assert.equal(paths.size,33);
assert.equal(partial.size,13);
report();
