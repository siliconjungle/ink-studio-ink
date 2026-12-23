import {point,xyz,axes} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

const zero=[0,0,0],identity=[1,0,0,0,1,0,0,0,1];
const triple=v=>Array.isArray(v)?v:[v,v,v];
const copy=v=>Array.isArray(v)?v.slice():v;
const vector=(a,n=3)=>Array.isArray(a)&&a.length===n&&Array.from(a).every(Number.isFinite);
const inRange=(x,lo,hi)=>Number.isFinite(x)&&x>=lo&&x<=hi;
const name=s=>typeof s==='string'&&!!s.trim()&&!(s in Object.prototype);
const mask=(list,allowed)=>list===undefined||Array.isArray(list)&&Array.from(list).every(p=>name(p)&&(!allowed||allowed.has(p)));
const unique=list=>Object.freeze([...new Set(list)]);
const rotation=p=>({angles:point(p.rot||zero),useAngles:!!p.rot,
  turn:axes(p.turn||identity),useTurn:!!p.turn,single:p.turn instanceof Float32Array});

function interval(layer,duration){
  const {start=0,end=duration,in:first=0,out:last=layer.source.dur,speed,loop=false}=layer;
  return {start,stop:end,first,last,speed:speed??0,auto:speed==null,loop:!!loop};
}
function finiteTime(t){
  if(!Number.isFinite(t))throw TypeError('Motion layer time must be finite');
}
function weightKeys(input,start,stop,eases,order){
  if(inRange(input,0,1))return input;
  if(!Array.isArray(input)||!input.length||input.length>512)
    throw TypeError('Layer weight needs a number or up to 512 curve keys');
  const rows=Array.from(input,entry=>{
    const [t,value,ease='smooth',handles]=Array.isArray(entry)?entry:[];
    const bezier=handles===undefined||ease==='bezier'&&vector(handles,4)&&handles.every(v=>v>=0&&v<=1);
    if(!inRange(t,start,stop)||!inRange(value,0,1)||!eases.includes(ease)||!bezier)
      throw TypeError('A weight key needs shot time, weight, and valid easing handles');
    const key=[t,value,ease];
    if(handles)key.push(Object.freeze(handles.slice()));
    return Object.freeze(key);
  });
  const sorted=order(rows.map(key=>key[0])).map(index=>rows[index]);
  if(sorted.some((key,i)=>i&&key[0]===sorted[i-1][0]))throw RangeError('Layer weight times must be unique');
  return Object.freeze(sorted);
}

// Procedural clocks can be authored in exact frame units. They have their
// own compiled graph, including rational time and embedded speed cues.
function clockFor(id,clock,row,P){
  if(!P.graphTypes.validator('record')(clock)||Object.keys(clock).some(key=>!['phase','cues'].includes(key)))
    throw TypeError('Motion layer clocks accept phase and cues: '+id);
  const {first,last,start,stop,loop,speed,auto}=row,T=P.takeTime;
  const diff=(x,y)=>T.sub(T.read(x),T.read(y));
  const rate=auto?T.div(diff(last,first),diff(stop,start)):undefined;
  const source=P.animationGraph.compileClock({...clock,phase:clock.phase===undefined?0:clock.phase,
    range:[first,last],rate:auto?T.seconds(rate):speed,delay:start,mode:loop?'loop':'hold'},{rate});
  return {source,spec:P.data.freeze(P.data.clone(clock))};
}

export function motionLayers(I,E,A,load){
  const sourceTime=(layer,time,duration)=>layer.sourceClock
    ?layer.sourceClock.sample(time).value:numberValue(I.source_time(interval(layer,duration),time));
  const interpolate=(a,b,w)=>xyz(I.position(point(a),point(b),w));
  function mix(pose,layer,time,weight,duration){
    const values=layer.source?layer.source.sample(sourceTime(layer,time,duration),{},{sourceTime:true}):layer.values;
    if(!values)return;
    for(const part of layer.parts??Object.keys(values)){
      if(!name(part)||!Object.hasOwn(values,part))continue;
      const src=values[part];
      if(['rot','turn','pos','scale','show'].every(k=>src[k]===undefined))continue;
      const dst=Object.hasOwn(pose,part)?pose[part]:(pose[part]={});
      if(src.pos!==undefined){
        if(!vector(src.pos))throw TypeError('An override position must be XYZ on '+part);
        dst.pos=weight===1?src.pos.slice():interpolate(dst.pos??zero,src.pos,weight);
      }
      if(src.rot!==undefined||src.turn!==undefined){
        if(src.rot!==undefined&&!vector(src.rot)||src.turn!==undefined&&!vector(src.turn,9))
          throw TypeError('Invalid override rotation on '+part);
        if(weight===1){
          delete dst.turn;
          delete dst.rot;
          if(src.rot!==undefined)dst.rot=src.rot.slice();
          if(src.turn!==undefined)dst.turn=src.turn.slice();
        }else{
          const result=I.rotation(rotation(dst),rotation(src),weight);
          if(!result.valid)throw RangeError('A blended turn must be invertible and orientation-preserving');
          dst.rot=xyz(result.angles);
          delete dst.turn;
        }
      }
      if(src.scale!==undefined){
        if(!Number.isFinite(src.scale)&&!vector(src.scale))throw TypeError('Invalid override scale on '+part);
        const prev=dst.scale??1;
        dst.scale=weight===1?copy(src.scale):Array.isArray(prev)||Array.isArray(src.scale)?
          interpolate(triple(prev),triple(src.scale),weight):I.scalar(prev,src.scale,weight);
      }
      if(src.show!==undefined&&I.visible(weight)){
        if(!Number.isFinite(src.show))throw TypeError('Invalid override visibility on '+part);
        dst.show=src.show;
      }
    }
  }
  function create({duration,sources={},layers=[],parts}={}){
    if(!Number.isFinite(duration)||duration<=0||!sources||typeof sources!=='object'||!mask(parts)||
       !Array.isArray(layers)||layers.length>64)
      throw TypeError('Motion layers need a positive duration, native source clips, and up to 64 layers');
    const library=Object.freeze({...sources}),selection=parts&&unique(parts),allowed=parts&&new Set(parts);
    const indexed=new Map(),native=[];
    const specs=Object.freeze(Array.from(layers,item=>{
      const {id,label=id,clip,start=0,end=duration,in:first=0,out,speed,loop=false,enabled=true,
        weight=1,clock,parts}=item??{};
      const source=Object.hasOwn(library,clip)&&library[clip],last=out??source?.dur;
      const row={start,stop:end,first,last,auto:speed===undefined,speed:speed??0,loop};
      if(!name(id)||indexed.has(id)||typeof label!=='string'||!label.trim()||!name(clip)||typeof source?.sample!=='function'||
         ![source.dur,start,end,first,last].every(Number.isFinite)||speed!==undefined&&!Number.isFinite(speed)||
         typeof loop!=='boolean'||typeof enabled!=='boolean'||!mask(parts,allowed)||!I.valid(row,duration,source.dur))
        throw TypeError('Invalid motion layer or part mask: '+id);
      const timing=clock===undefined?null:clockFor(id,clock,row,load('KIT.procedural'));
      const spec=Object.freeze({id,label,clip,start,end,in:first,out:last,...(speed!==undefined&&{speed}),loop,enabled,
        weight:weightKeys(weight,start,end,load('KIT.anim.EASES'),E.order),
        ...(timing&&{clock:timing.spec}),...(parts!==undefined&&{parts:unique(parts)})});
      indexed.set(id,spec);
      native.push(Object.freeze({...spec,parts:spec.parts??selection,source,mode:'override',...(timing&&{sourceClock:timing.source})}));
      return spec;
    }));
    Object.freeze(native);
    const rebuild=layers=>create({duration,sources:library,layers,parts:selection});
    return Object.freeze({duration,layers:specs,native,
      at(time,{enabled=true}={}){
        finiteTime(time);
        return native.map((layer,order)=>{
          const active=I.active(interval(layer,duration),time,!!enabled&&layer.enabled);
          return {id:layer.id,order,weight:active?A.influence(layer,time,duration):0,
            sourceTime:active?sourceTime(layer,time,duration):null};
        });
      },
      apply(pose,time){
        finiteTime(time);
        return A.layers(pose,native,time,duration,'base');
      },
      edit(id,patch){
        if(!indexed.has(id))throw RangeError('Unknown motion layer: '+id);
        return rebuild(specs.map(row=>row.id===id?{...row,...patch,id}:row));
      },
      arrange(ids){
        if(!Array.isArray(ids)||ids.length!==specs.length||new Set(ids).size!==ids.length||
           Array.from(ids).some(id=>!indexed.has(id)))throw RangeError('Supply every layer ID exactly once');
        return rebuild(ids.map(id=>indexed.get(id)));
      }
    });
  }
  return {create,mix};
}
