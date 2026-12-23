import {point,xyz,axes} from './geometry-values.mjs';
import {inspectPoses} from './animation-contacts.mjs';

const idOf=id=>typeof id==='string'&&!!id.trim()&&!(id in Object.prototype);
const triple=v=>Array.isArray(v)&&v.length===3&&Array.from(v).every(Number.isFinite);
const range=(I,n,lo,hi)=>typeof n==='number'&&I.range(n,lo,hi);
const clock=({keys,enabled,intensity,lookback,threshold,copies=0,opacity=0,width=0,samples=0})=>({
  keys:keys.map(([at,amount,ease])=>({at,amount,ease})),enabled,intensity,lookback,threshold,copies,opacity,width,samples
});
const state=({id,kind,parts},amount)=>({id,kind,parts,amount});
const native=s=>({base:point(s.base),tip:point(s.tip)});
function normalize(I,E,V,eases,duration,colors,definition){
  const {id,kind,parts,keys,enabled=true,intensity=1,axis,base,tip,color,
    lookback=(kind==='stretch'||kind==='smear') ? .075 : .28,threshold=.02,strength=.65,preserveVolume=true,
    length=.6,gain=.1,copies=3,opacity=.42,width=.07,spacing=.055,samples=8}=definition||{};
  const inRange=(n,lo,hi)=>range(I,n,lo,hi);
  if(!idOf(id)||!['stretch','smear','trail','sweep'].includes(kind)||typeof enabled!=='boolean'||
    !inRange(intensity,0,1)||!Array.isArray(keys)||!keys.length||
    (parts!==undefined&&(!Array.isArray(parts)||!parts.length||!parts.every(idOf)))||
    (axis!==undefined&&(!triple(axis)||V.len(axis)<1e-8))||
    (base===undefined)!==(tip===undefined)||(base!==undefined&&(!triple(base)||!triple(tip)||V.dist(base,tip)<1e-8))||
    (color!==undefined&&(!Number.isInteger(color)||color<0||color>=colors))||
    !inRange(lookback,.001,4)||!inRange(threshold,0,10000))
    throw new TypeError('Invalid Motion FX timing, targets, or settings: '+id);
  if((kind==='stretch'&&(!inRange(strength,-.9,4)||typeof preserveVolume!=='boolean'))||
    (kind==='smear'&&(!inRange(length,0,20)||!inRange(gain,0,4)))||
    (kind==='trail'&&(!Number.isInteger(copies)||!inRange(copies,1,12)||!inRange(opacity,0,1)))||
    (kind==='sweep'&&(!inRange(width,.001,5)||!inRange(spacing,.005,2)||!Number.isInteger(samples)||!inRange(samples,2,25))))
    throw new RangeError('Motion FX parameters exceed their supported range: '+id);
  const timed=Array.from(keys,key=>{
    const [t,value,ease='smooth']=Array.isArray(key)?key:[];
    if(!inRange(t,0,duration)||!inRange(value,0,1)||!eases.includes(ease))
      throw new TypeError('An effect key needs a time, intensity, and easing: '+id);
    return Object.freeze([t,value,ease]);
  });
  const ordered=E.order(timed.map(key=>key[0])).map(i=>timed[i]);
  if(ordered.some((k,i)=>i&&k[0]===ordered[i-1][0]))throw new Error('Effect key times must be unique: '+id);
  const mask=parts&&Object.freeze([...new Set(parts)]);
  return Object.freeze({id,kind,parts:mask,keys:Object.freeze(ordered),enabled,intensity,lookback,threshold,
    ...(axis&&{axis:Object.freeze(V.norm(axis))}),...(base&&{base:Object.freeze(base.slice()),tip:Object.freeze(tip.slice())}),
    ...(color!==undefined&&{color}),...(kind==='stretch'&&{strength,preserveVolume}),...(kind==='smear'&&{length,gain}),
    ...(kind==='trail'&&{opacity,copies}),...(kind==='sweep'&&{width,spacing,samples})});
}
function checkParts(layer,parts){
  if(layer.parts?.some(name=>!parts.has(name)))throw new Error('Unknown Motion FX part in '+layer.id);
}
function bindParts(I,world,actor,limit,capture){
  const parts=new Map();
  for(const [name,part] of Object.entries(actor.parts)){
    if(!part.ids.length)continue;
    let box=I.empty();
    for(let i=0;i<part.ids.length;i+=256){
      const page=Array.from(part.ids.slice(i,i+256),id=>point(world.data.subarray(16*id,16*id+3)));
      box=I.expand(box,page);
    }
    const out=I.geometry(box,point(part.base),point(part.axis),part.height,part.ids.length,limit);
    const model=capture(world,undefined,{indices:out.indices.map(i=>part.ids[i])});
    parts.set(name,{model,center:xyz(out.center),base:xyz(out.base),tip:xyz(out.tip),size:out.size});
  }
  return parts;
}
function sampleReader(puppet,source,solve){
  let last=NaN;
  return time=>{
    if(time===last)return;
    for(const part of Object.values(puppet.parts))part.frame.length=0;
    puppet.pose={};
    source(time,puppet);
    solve(puppet.pose);
    last=time;
  };
}
function deformation(I,D,read,puppet,name,shape,layer,plan){
  const part=puppet.parts[name];
  const center=part.D?part.D(shape.center):shape.center;
  const current=puppet.point(name,shape.center),matrix=part.A;
  read(plan.start);
  const prior=plan.span?puppet.point(name,shape.center):current;
  const opts={axis:point(layer.axis??[0,0,0]),explicit:!!layer.axis,strength:layer.strength??0,
    limit:layer.length??0,gain:layer.gain??0,threshold:layer.threshold,stretch:layer.kind==='stretch'};
  const warp=I.warp(opts,shape.size,point(center),axes(matrix),point(current),point(prior),plan.span,plan.amount);
  if(!warp.enabled)return;
  if(opts.stretch)return D.squash(center,xyz(warp.axis),warp.stretch,layer.preserveVolume);
  return D.smear({dir:xyz(warp.axis),length:warp.smear,extent:warp.extent,front:xyz(warp.front)});
}
function history(I,draw,read,puppet,name,shape,layer,plan,status){
  if(!plan.span)return;
  const part=puppet.parts[name],base=layer.base??shape.base,tip=layer.tip??shape.tip;
  const frame=()=>({base:puppet.point(name,base),tip:puppet.point(name,tip)});
  const now=frame();
  read(plan.start);
  const old=frame(),initial=draw.count;
  if(layer.kind==='trail'){
    if(!I.moving([native(now),native(old)],plan.minimum)||!shape.model.count)return;
    for(const {at,opacity} of plan.trail){
      read(at);
      if(puppet.pose[name]?.show===0)continue;
      if(!draw.model(shape.model,part.t,{matrix:part.A,deform:part.D??undefined,opacity,color:layer.color}))
        status.budgetSkipped++;
    }
  }else{
    const sections=plan.sweep.map(at=>{read(at);return frame();});
    if(!I.moving(sections.map(native),plan.minimum))return;
    if(!draw.sweep(sections,{width:plan.width,spacing:layer.spacing,color:layer.color??1}))status.budgetSkipped++;
  }
  status.splats+=draw.count-initial;
}
export function motionFx(I,E,V,D,frameSplats,load){
  return function create(builder,{duration,effects=[],capacity=4096,trailLimit=512}={}){
    if(!Number.isFinite(duration)||duration<=0||!Number.isSafeInteger(capacity)||capacity<1||capacity>65536||
      !Number.isInteger(trailLimit)||trailLimit<1||trailLimit>2048)
      throw new TypeError('Motion FX needs a duration and bounded splat budget');
    const paletteLength=builder.P.length;
    let puppet,source,stage,layers,clocks,parts,status=[],applied=[],muted=false,emitted=0;
    function publish(definitions){
      if(!Array.isArray(definitions)||definitions.length>32)throw new RangeError('Motion FX supports up to 32 layers');
      const next=Array.from(definitions,definition=>{
        const effect=normalize(I,E,V,load('KIT.anim.EASES'),duration,paletteLength,definition);
        if(puppet)checkParts(effect,parts);
        return effect;
      });
      if(new Set(next.map(row=>row.id)).size!==next.length)throw new Error('Motion FX IDs must be unique');
      clocks=next.map(clock);
      return layers=Object.freeze(next);
    }
    publish(effects);
    function at(time){
      if(!Number.isFinite(time))throw new TypeError('Motion FX time must be finite');
      return I.at(clocks,time).map((amount,i)=>state(layers[i],amount));
    }
    const sprites=frameSplats(builder,capacity,(draw,dt,time)=>{
      const plans=I.plan(clocks,time,muted),maps=[];
      status=plans.map((p,i)=>({...state(layers[i],p.amount),deformed:0,splats:0,budgetSkipped:0}));
      if(!status.some(s=>s.amount>0)){emitted=0;return;}
      inspectPoses(puppet,solve=>{
        const read=sampleReader(puppet,source,solve);
        for(const [i,row] of status.entries()){
          if(!row.amount)continue;
          const layer=layers[i];
          for(const name of layer.parts??parts.keys()){
            const shape=parts.get(name);
            read(time);
            if(puppet.pose[name]?.show===0)continue;
            if(layer.kind==='stretch'||layer.kind==='smear'){
              const map=deformation(I,D,read,puppet,name,shape,layer,plans[i]);
              if(map){maps.push([name,map]);row.deformed++;}
            }else history(I,draw,read,puppet,name,shape,layer,plans[i],row);
          }
        }
      });
      for(const [part,map] of maps)puppet.deformVisual(part,map);
      applied=maps;
      emitted=draw.count;
    });
    function bind(world,actor,sample){
      if(stage||!world?.anim?.rows||actor?.anim!==world.anim||!actor.parts||
        typeof actor.deformVisual!=='function'||typeof sample!=='function')
        throw new TypeError('Bind Motion FX once with a finished puppet world and source pose callback');
      const next=bindParts(I,world,actor,trailLimit,frameSplats.capture);
      for(const layer of layers)checkParts(layer,next);
      const {rows}=world.anim,adapter={D:world.data,N:world.count,rows,touch(id){rows[id>>9]=1;}};
      sprites.bind(adapter);
      stage=adapter;puppet=actor;source=sample;parts=next;
    }
    function apply(time,{before=false}={}){
      if(!stage||!Number.isFinite(time)||typeof before!=='boolean')
        throw new TypeError('Bind Motion FX before applying a finite time');
      for(const [name,map] of applied){
        const visual=puppet.parts[name].visual,index=visual.indexOf(map);
        if(index!==-1)visual.splice(index,1);
      }
      applied=[];
      muted=before;
      try{sprites.update(0,time,stage);}
      finally{muted=false;}
      return {time,layers:status,emitted};
    }
    return Object.freeze({duration,first:sprites.first,capacity,bind,at,apply,effects:()=>layers,setEffects:publish,
      edit(id,patch){
        if(!layers.some(row=>row.id===id))throw new Error('Unknown Motion FX layer: '+id);
        return publish(layers.map(row=>row.id===id?{...row,...patch,id}:row));
      }});
  };
}
