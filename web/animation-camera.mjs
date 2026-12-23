import {point,xyz} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const zero=[0,0,0],standard={eye:zero,right:[1,0,0],up:[0,1,0],back:[0,0,1]};
const format='ink-studio/camera-impulses';
const settingsKeys=['seed','translationLimit','rotationLimit','maxImpulses'];
const common=['id','time','translation','rotation','space','frequency','weight','seed','enabled'];
const impulseKeys=common.concat('direction','source','falloff','propagationSpeed','duration','damping','attack',
  'release','profile','lever','angularGain');
const layerKeys=common.concat('octaves','persistence','fadeIn');
const presetRows={
  recoil:{profile:'spring',space:'camera',duration:.42,frequency:17,damping:17,
    translation:[0,0,.12],rotation:[.045,0,.002]},
  crash:{profile:'spring',space:'impact',duration:1.7,frequency:5,damping:3.5,
    translation:[0,0,.42],rotation:[.012,.018,.018],lever:[0,.5,0],angularGain:.5,
    falloff:{inner:2,outer:24,power:1.5}},
  thunder:{profile:'shake',space:'impact',duration:3.4,frequency:1.8,damping:.7,attack:.12,
    translation:[0,.065,.035],rotation:[.004,.005,.003],falloff:{inner:0,outer:220,power:1.2},propagationSpeed:80}
};
function check(ok,message){
  if(!ok)throw TypeError('Camera impulses: '+message);
}
const record=v=>v&&typeof v==='object'&&[Object.prototype,null].includes(Object.getPrototypeOf(v))&&!Array.isArray(v);
const fields=(v,keys)=>record(v)&&Object.keys(v).every(k=>keys.includes(k));
const idOK=x=>typeof x==='string'&&/^[A-Za-z0-9_][A-Za-z0-9_.:-]{0,95}$/.test(x)&&
  !['prototype','__proto__','constructor'].includes(x);
const range=(x,a,b)=>Number.isFinite(x)&&x>=a&&x<=b;
const integer=(x,lo,hi)=>Number.isSafeInteger(x)&&range(x,lo,hi);
const seedOK=x=>integer(x,0,0xffffffff);
const vector=v=>Array.isArray(v)&&v.length===3&&v.every(x=>range(x,-1e6,1e6));
const validTime=t=>range(t,0,1e12);
function immutable(value){
  if(value&&typeof value==='object'){
    for(const v of Object.values(value))immutable(v);
    Object.freeze(value);
  }
  return value;
}
function copy(value,depth=0){
  check(depth<=32,'data nesting budget exceeded');
  if(Array.isArray(value))return value.map(x=>copy(x,depth+1));
  if(record(value)){
    const pairs=[];
    for(const [k,v] of Object.entries(value))if(v!==undefined)pairs.push([k,copy(v,depth+1)]);
    return Object.fromEntries(pairs);
  }
  check(value===null||typeof value==='string'||typeof value==='boolean'||Number.isFinite(value),'expected finite JSON data');
  return value;
}
function attenuation(input){
  if(input===undefined||input===false)return;
  check(fields(input,['inner','outer','power']),'invalid distance falloff');
  const {inner=0,outer=20,power=2}=input;
  check(range(inner,0,1e6)&&range(outer,0,1e6)&&outer>inner&&range(power,.05,16),
    'falloff needs increasing radii and a positive power');
  return {inner,outer,power};
}
function packEvent(row){
  return {time:row.time,duration:row.duration,translation:point(row.translation),rotation:point(row.rotation),
    space:row.space,directed:!!row.direction,direction:point(row.direction||zero),
    located:!!row.source,source:point(row.source||zero),falloff:row.falloff?
      {enabled:true,...row.falloff}:{enabled:false,inner:0,outer:1,power:1},
    propagationSpeed:row.propagationSpeed,frequency:row.frequency,damping:row.damping,attack:row.attack,
    release:row.release,profile:row.profile,weight:row.weight,seed:row.seed,lever:point(row.lever||zero),
    angularGain:row.lever?row.angularGain:0,enabled:row.enabled};
}
function packLayer({id,translation,rotation,...row}){
  return {...row,translation:point(translation),rotation:point(rotation)};
}
function unpackFrame(frame,time,events,layers){
  const contributions=frame.contributions.map(c=>{
    const meta={age:c.age,gain:c.gain,translation:xyz(c.translation),rotation:xyz(c.rotation)};
    if(c.handheld){
      const {id,frequency,space}=layers[c.index];
      return {id,type:'handheld',...meta,frequency,space};
    }
    const {id,profile,space}=events[c.index];
    return {id,type:'impulse',...meta,arrival:c.arrival,delay:c.delay,distance:c.distance,envelope:c.wave,profile,space};
  });
  const pending=frame.pending.map(({index,arrival,delay,distance,gain})=>({
    id:events[index].id,arrival:numberValue(arrival),delay:numberValue(delay),distance,gain
  }));
  return immutable({time,translation:xyz(frame.translation),rotation:xyz(frame.rotation),
    contributions,pending,limits:{translationScale:frame.translationScale,rotationScale:frame.rotationScale},
    activeCount:contributions.length});
}

// Dynamic objects, property checks, ownership and callbacks stay at the JS
// boundary. Ink receives packed values, never a live world or an event ID.
export function cameraImpulses(I,E){
  const cache=new WeakMap();
  function event(raw,fallback,at,base){
    check(fields(raw,impulseKeys),'unknown impulse field');
    const {id=fallback,time=at,duration=.7,translation=zero,rotation=zero,space='camera',direction,source,
      propagationSpeed=0,frequency=12,damping=7,attack=.015,release=duration*.2,profile='spring',weight=1,
      lever,angularGain=0,enabled=true}=raw;
    check(idOK(id)&&validTime(time)&&range(duration,1e-4,3600)&&vector(translation)&&vector(rotation)&&
      ['camera','world','impact'].includes(space)&&['spring','shake','pulse'].includes(profile)&&
      range(frequency,.01,240)&&range(damping,0,1000)&&range(attack,0,duration)&&range(release,1e-6,duration)&&
      range(weight,0,16)&&(raw.seed===undefined||seedOK(raw.seed))&&typeof enabled==='boolean','invalid impulse settings');
    check((direction===undefined||vector(direction)&&I.valid_direction(point(direction)))&&
      (source===undefined||vector(source))&&(space!=='impact'||source!==undefined||direction!==undefined)&&
      (direction===undefined||space==='impact'),'impact space needs a source or nonzero world direction');
    check(range(propagationSpeed,0,1e6)&&(!propagationSpeed||source!==undefined)&&
      (lever===undefined||vector(lever))&&range(angularGain,0,100),'invalid propagation or angular leverage');
    const falloff=attenuation(raw.falloff);
    check(!falloff||source!==undefined,'distance falloff needs a source');
    return {id,time,duration,translation:translation.slice(),rotation:rotation.slice(),space,
      ...(direction&&{direction:xyz(I.direction(point(direction)))}),...(source&&{source:source.slice()}),
      ...(falloff&&{falloff}),propagationSpeed,frequency,damping,attack,release,profile,weight,
      seed:raw.seed??I.seed_for(base,id),...(lever&&{lever:lever.slice()}),angularGain,enabled};
  }
  function handheld(raw,base){
    check(fields(raw,layerKeys),'unknown handheld field');
    const {id,translation=[.006,.009,.002],rotation=[.001,.0012,.0008],space='camera',frequency=.65,
      octaves=3,persistence=.45,weight=1,time=0,fadeIn=.5,enabled=true}=raw;
    check(idOK(id)&&vector(translation)&&vector(rotation)&&['camera','world'].includes(space)&&
      range(frequency,.01,120)&&integer(octaves,1,5)&&range(persistence,0,1)&&range(weight,0,16)&&
      (raw.seed===undefined||seedOK(raw.seed))&&validTime(time)&&range(fadeIn,0,60)&&typeof enabled==='boolean',
      'invalid handheld layer');
    return {id,translation:translation.slice(),rotation:rotation.slice(),space,frequency,octaves,persistence,
      weight,seed:raw.seed??I.seed_for(base,id),time,fadeIn,enabled};
  }
  function camera(pose){
    check(record(pose)&&[pose.eye,pose.right,pose.up,pose.back].every(vector),
      'expected an unshaken eye and orthonormal camera basis');
    const axes={x:point(pose.right),y:point(pose.up),z:point(pose.back)};
    check(I.valid_basis(axes),'camera basis must be right-handed and orthonormal');
    return {eye:point(pose.eye),axes};
  }
  function order(values,encode){
    const names=values.slice().sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
    const rows=E.order(names.map(row=>row.time)).map(index=>names[index]);
    return {rows,input:rows.map(encode)};
  }
  function create(def={}){
    check(fields(def,[...settingsKeys,'impulses','handheld']),'unknown configuration field');
    const {seed=1,translationLimit=1,rotationLimit=.35,maxImpulses=256,impulses=[],handheld:initial=[]}=def;
    const settings={seed,translationLimit,rotationLimit,maxImpulses};
    check(seedOK(seed)&&range(translationLimit,0,100)&&range(rotationLimit,0,Math.PI)&&integer(maxImpulses,1,2048)&&
      Array.isArray(impulses)&&impulses.length<=maxImpulses&&Array.isArray(initial)&&initial.length<=32,
      'invalid limits, seed or history budget');
    let events=impulses.map((v,i)=>event(v,'impulse.'+(i+1),0,seed)),layers=initial.map(v=>handheld(v,seed));
    const distinct=rows=>new Set(rows.map(v=>v.id)).size===rows.length;
    check(distinct(events)&&distinct(layers),'duplicate impulse or handheld ID');
    let serial=events.length,clock={time:0,compensation:0},history,channels;
    function sample(time=clock.time,{pose=standard}={}){
      check(validTime(time),'sample time must be nonnegative and finite');
      const view=camera(pose);
      history??=order(events,packEvent);
      channels??=order(layers,packLayer);
      const result=I.sample(history.input,channels.input,view,time,translationLimit,rotationLimit);
      return unpackFrame(result,time,history.rows,channels.rows);
    }
    function emit(raw){
      check(events.length<maxImpulses,'impulse history budget reached; cancel, prune or clear history');
      let next=serial;
      do{
        next++;
        check(Number.isSafeInteger(next),'serial budget exceeded');
      }while(events.some(v=>v.id==='impulse.'+next));
      const row=event(raw,'impulse.'+next,clock.time,seed);
      check(!events.some(v=>v.id===row.id),'duplicate impulse ID');
      events.push(row);
      serial=next;
      history=null;
      return row.id;
    }
    function snapshot(){
      return {format,version:1,...clock,serial,settings:{...settings},impulses:copy(events),handheld:copy(layers)};
    }
    const initialState=snapshot();
    function restore(saved){
      check(record(saved)&&saved.format===format&&saved.version===1&&validTime(saved.time)&&
        Number.isFinite(saved.compensation??0)&&I.valid_compensation(saved.time,saved.compensation??0)&&
        Array.isArray(saved.impulses)&&Array.isArray(saved.handheld)&&Number.isSafeInteger(saved.serial)&&saved.serial>=0&&
        fields(saved.settings,settingsKeys)&&settingsKeys.every(key=>saved.settings[key]===settings[key]),'incompatible checkpoint');
      const checked=create({...settings,impulses:saved.impulses,handheld:saved.handheld}).snapshot();
      events=checked.impulses.map(v=>event(v,v.id,0,seed));
      layers=checked.handheld.map(v=>handheld(v,seed));
      history=channels=null;
      serial=saved.serial;
      clock={time:saved.time,compensation:saved.compensation??0};
      return api;
    }
    const api=Object.freeze({sample,emit,impulse:emit,snapshot,restore,reset:()=>restore(initialState),
      get time(){return clock.time;},
      advance(dt,context){
        check(range(dt,0,1e6)&&validTime(clock.time+dt),'advance needs bounded nonnegative seconds');
        clock=I.advance(clock,dt);
        return sample(clock.time,context);
      },
      seek(time,context){
        check(validTime(time),'seek needs nonnegative seconds');
        clock={time,compensation:0};
        return sample(time,context);
      },
      setLayer(raw){
        check(record(raw)&&idOK(raw.id),'handheld edits need an ID');
        const index=layers.findIndex(l=>l.id===raw.id);
        const next=handheld({...layers[index],...raw},seed);
        check(index>=0||layers.length<32,'handheld layer budget reached');
        if(index<0)layers.push(next);else layers[index]=next;
        channels=null;
        return api;
      },
      removeLayer(id){layers=layers.filter(v=>v.id!==id);channels=null;return api;},
      cancel(id){events=events.filter(v=>v.id!==id);history=null;return api;},
      clear(){events=[];history=null;return api;},
      prune(before){
        check(validTime(before),'prune needs nonnegative seconds');
        events=events.filter(v=>I.keep(packEvent(v),before));
        history=null;
        return api;
      },
      bind(world){
        check(record(world),'bind needs a mutable world');
        const previous=world.cameraImpulses;
        world.cameraImpulses=api;
        check(world.cameraImpulses===api,'world must allow a live camera binding');
        return ()=>{
          if(world.cameraImpulses!==api)return;
          if(previous===undefined)delete world.cameraImpulses;else world.cameraImpulses=previous;
        };
      }
    });
    return api;
  }
  function prepare(raw){
    if(raw===undefined||raw===false)return null;
    if(typeof raw?.sample==='function')return raw;
    check(record(raw),'expected a motion definition or live impulse sampler');
    if(!cache.has(raw))cache.set(raw,create(raw));
    return cache.get(raw);
  }
  function frame(world={},options={},pose){
    if(options.lockCamera)return null;
    const engine=prepare(options.cameraImpulses??world.cameraImpulses??world.look?.cameraImpulses);
    if(!engine)return null;
    const time=options.cameraImpulseTime??options.cameraTime??world.timeDomains?.read('camera').sampleTime??
      options.time??options.t??world.lookSnapshot?.time??engine.time??0;
    return engine.sample(time,{pose});
  }
  function preset(name,overrides={}){
    check(Object.hasOwn(presetRows,name)&&record(overrides),'unknown preset');
    const row={...copy(presetRows[name]),...copy(overrides)};
    if(row.source===undefined){
      if(row.space==='impact'&&row.direction===undefined)row.direction=[0,0,1];
      delete row.falloff;
      delete row.propagationSpeed;
    }
    event(row,'preset',0,1);
    return immutable(row);
  }
  return {create,prepare,frame,preset,restore:saved=>create(saved.settings).restore(saved)};
}
