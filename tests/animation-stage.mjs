import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/animation/stage.mjs';
import {functions as R} from '../build/animation/raised.mjs';
import {functions as G} from '../build/geometry/math.mjs';
import {functions as Q} from '../build/animation/grid.mjs';
import {functions as C} from '../build/animation/domains.mjs';
import {functions as T} from '../build/animation/timecode.mjs';
import {functions as sky} from '../build/portsky/core.mjs';
import {functions as weather} from '../build/portsky/weather.mjs';
import {functions as color} from '../build/portcolor/art.mjs';
import {functions as lens} from '../build/portlens/optics.mjs';
import {math} from '../web/geometry.mjs';
import {stageQueries} from '../web/animation-grid.mjs';
import {stages} from '../web/animation-stage.mjs';
import {timecode} from '../web/animation-timecode.mjs';
import {timeDomains} from '../web/animation-domains.mjs';
import {emitters} from '../web/portsky-volume.mjs';
import {climate} from '../web/portsky-climate.mjs';
import {installArt} from '../web/portcolor-art.mjs';
import {exposure} from '../web/portlens-optics.mjs';

const {near,report}=suite('Stage playback, live systems, routed fixed steps, palette, wind and pose history');
const A=original.KIT,geometry=math(G),get=key=>key.split('.').reduce((item,k)=>item[k],original);
const paths=new Map([['KIT.seed',geometry.seed],['SceneExposure.settings',exposure(lens,{}).settings],
  ['KIT.atmosphere.emitters.history',emitters(sky).history]]);
const load=key=>{
  if(paths.has(key))return paths.get(key);
  const fn=get(key);
  if(key!=='KIT.procedural.data.freeze')assert.notEqual(typeof fn,'function',key);
  return fn;
};
const wind=climate(weather,load);
for(const key of ['timeline','wind','opticalWeather'])paths.set('EnvironmentFrame.'+key,wind[key]);
installArt({ink:()=>color,original:get,provide:(key,fn)=>paths.set(key,fn)});
const B={...stages(I,R,geometry.V,stageQueries(Q).pick,load),rnd:geometry.rnd,
  timeDomains:timeDomains(C,R,timecode(T,get),load)};
const target={socket:'hand'},origin=[0,0,0],ray=[0,0,1];
function scene(K,n=518){
  const data=new Float32Array(n*16),pal=[0x102030,0x71a235,0,0x102030];
  for(let i=0;i<n;i++)data.set([i*.01,.4,i+.25,i%3?.2:1,.12,0,0,[0x302010,0x35a271,0,55][i%4]],i*16);
  data.set([0,0,1,2],16);
  const W={data,count:n,pal,atmosphereEmitters:{targets:[target,{socket:'skip',entity:1}],lifetime:1.5}};
  const stage=K.stage(W);
  assert.equal(W.anim,stage);
  assert.notEqual(stage.D,stage.base);
  assert.equal(stage.D,W.data);
  assert.equal(stage.clockFor({}),undefined);
  assert.equal(stage.hasIndependentCloth(),false);
  return stage;
}
function local(K){
  const st=scene(K),log=[],rolls=Array.from({length:9},()=>K.rnd()),index=K.palIndex(st);
  assert.equal(index[0],3);
  let pass=0,shift=0;
  const system=name=>({
    bind(s){assert.equal(s,st);log.push([name,'bind']);},
    pre(dt,t,s,clock){log.push([name,'pre',dt,t,clock?.id]);},
    update(dt,t,s,clock){
      log.push([name,'update',dt,t,clock?.id]);
      if(name==='a'&&pass===0)s.add(system('late'));
      if(name==='a'){s.repaintAll([0,512,512,2]);s.touch(517);}
    },
    post(dt,t,s,clock){log.push([name,'post',dt,t,clock?.id]);if(name==='a'&&pass===0)s.repaint(516);},
    poke(hit,o,d,t,s){assert.equal(s,st);log.push([name,'poke',hit,o,d,t]);}
  });
  st.add({...system('a'),paint(i,c,s){
    log.push(['first',i,c.slice()]);
    if(i===0)s.repaint(4);
    c[0]=c[0]+.03;c[1]=i===4?5:.475;c[2]-=.6;c[3]*=.55;
  }});
  st.add({...system('b'),paint(i,c){log.push(['second',i,c.slice()]);c[1]=1-c[1];}});
  st.add({...system('cloth'),independentCloth:true});
  st.socket('hand',[.3,.5,.8],'arm',[0,2,0]);
  st.socket('fixed',origin);
  st.rig={bid:new Uint16Array(st.N).fill(8),has:name=>name==='arm',at(name,p){return [p[0]+shift,p[1]*.5,p[2]-.2];}};
  assert.equal(st.where('missing'),null);
  assert.equal(st.where('fixed'),origin);
  assert.equal(st.partOf(3),8);
  assert.equal(st.hasIndependentCloth(),true);
  for(const [dt,t] of [[.12,3],[.025,3.05],[-.4,3.1],[.05,3.5],[.051,3.5],[.0005,3.3]]){
    shift++;
    const separateCloth=pass%2===0;
    st.rows.fill(0);
    assert.equal(st.update(dt,t,{separateCloth}),true);
    if(separateCloth)st.advanceCloth(dt,t);
    log.push({dt:st.dt,t:st.time,origin:st.t0,rows:st.rows.slice(),hit:st.poke(origin,ray),
      pose:st.atmosphereSocket(target,t-.01),last:st.atmosphereSocket(target,t),point:st.where('hand')});
    pass++;
  }
  st.trackAtmosphere(null);
  log.push(st.atmosphereSocket(target,0),st.motionSettings());
  st.W.look={artDirection:{cadence:{cloth:9}}};
  const direction=st.motionSettings();
  assert.equal(direction,st.motionSettings());
  log.push(direction.cadence);
  st.motionDirection=null;
  assert.equal(st.motionSettings(),null);
  st.motionEnvironment={wind:[.3,-.6]};
  const wind=st.sceneWind();
  log.push(wind(1,2,3,4));
  st.motionEnvironment.skyTime=.35;
  log.push(wind(.25,1,2,.7));
  return {log,index,rolls,data:st.D,base:st.base};
}
near(local(A),local(B),'stage',0);
const definition={domains:{animation:{fps:24},simulation:{step:1/60,maxSteps:4},camera:{rate:.5},
  cloth:{step:.01,maxSteps:7,parent:'simulation'}},cues:[{id:'hold',type:'freeze',domain:'animation',time:.15,duration:.1}]};
function clocks(K,automatic){
  const st=scene(K,4),clocks=K.timeDomains.create(definition),log=[];
  const make=name=>({pre:(d,t,s,c)=>log.push([name,'pre',d,t,c.id]),post:(d,t,s,c)=>log.push([name,'post',d,t,c.id]),
    update:(d,t,s,c)=>log.push([name,'update',d,t,c.id,c.tick])});
  const main=st.add(make('main')),fixed=st.add(make('fixed'),{domain:'simulation'});
  const cloth=st.add({...make('fabric'),independentCloth:true},{domain:'cloth'});
  st.add({...make('inferred'),independentCloth:true});
  st.add(make('pan'),{domain:'camera'});
  assert.throws(()=>st.useTimeDomains(K.timeDomains.create()),/Unknown clock/);
  assert.equal(st.useTimeDomains(clocks,{advance:automatic}),st);
  assert.equal(st.W.timeDomains,clocks);
  assert.throws(()=>st.setTimeDomain({},'camera'));
  assert.throws(()=>st.setTimeDomain(main,'missing'));
  assert.throws(()=>st.add(make('bad'),{domain:'missing'}));
  let snapshot;
  for(let frame=0;frame<29;frame++){
    if(frame===5)snapshot=structuredClone(clocks.snapshot());
    if(frame===8)clocks.pause('camera');
    if(frame===11)clocks.restore(snapshot);
    if(frame===12)st.setTimeDomain(fixed,'animation');
    if(frame===13)st.setTimeDomain(fixed,'simulation');
    if(frame===18)st.setTimeDomain(cloth,null);
    if(frame===21)clocks.reset();
    if(frame===23)st.useTimeDomains(clocks,{advance:automatic});
    const dt=frame%7===0?.12:frame%3===0?0:.026;
    if(!automatic)clocks.advance(dt);
    st.update(dt,200+frame,{separateCloth:frame%2===0});
    st.advanceCloth(dt,200+frame);
    if(!automatic){st.update(dt,0);st.advanceCloth(dt,0);}
    log.push([st.time,st.dt,st.clockFor(main).id,st.clockFor(cloth).id,st.clockFor(fixed).id]);
  }
  return log;
}
for(const automatic of [true,false])near(clocks(A,automatic),clocks(B,automatic),'clock routes',0);
function interrupted(K){
  const st=scene(K,3),clocks=K.timeDomains.create(definition),seen=[];
  st.useTimeDomains(clocks,{advance:false});
  let fail=true;
  st.add({update(dt,t){seen.push(t);if(fail&&seen.length===2){fail=false;throw Error('recover');}}},{domain:'simulation'});
  clocks.advance(.08);
  assert.throws(()=>st.update(0,0),/recover/);
  st.update(0,0);st.update(0,0);
  return seen;
}
near(interrupted(A),interrupted(B),'interrupted tick',0);
report();
