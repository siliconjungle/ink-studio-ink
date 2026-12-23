import {point} from './geometry-values.mjs';

export function screenPrint(I,{prepare,shapes,channels}){
  const buffers=new WeakMap();
  function number(v,lo,hi,name){
    if(!Number.isFinite(v)||v<lo||v>hi)throw new RangeError('Screen print: invalid '+name);
    return v;
  }
  function vector(v,n,lo,hi,name){
    if(!Array.isArray(v)||v.length!==n)throw new TypeError('Screen print: invalid '+name);
    return Array.from(v,x=>number(x,lo,hi,name));
  }
  function mark(shape,u,v,area,footprint=0){
    if(!shapes.includes(shape))throw new TypeError('Screen print: unknown screen');
    number(u,-1e12,1e12,'screen coordinate');
    number(v,-1e12,1e12,'screen coordinate');
    number(area,0,1,'coverage');
    number(footprint,0,1e6,'footprint');
    return I.mark(shapes.indexOf(shape),u,v,area,footprint);
  }
  function separate(definition,rgb,{light=1}={}){
    const p=prepare(definition);
    if(!p)return [];
    const color=vector(rgb,3,0,1,'sample color');
    number(light,0,1,'lighting');
    const c=point(color.map((v,i)=>I.expose(v,p.paper[i],p.exposure,p.lighting,light)));
    return p.plates.map(plate=>{
      const value=I.channel(c,p.blackGeneration,channels.indexOf(plate.channel));
      const area=I.area(value,p.contrast,plate.invert,...plate.range,plate.gamma,plate.gain,p.dotGain);
      return {id:plate.id,area:plate.enabled?area:0,plate};
    });
  }
  function shade(definition,uv,rgb,{footprint=0,screen,light=1}={}){
    const p=prepare(definition);
    if(!p)return rgb;
    vector(uv,2,-1e6,1e6,'surface coordinate');
    vector(rgb,3,0,1,'sample color');
    number(footprint,0,1e6,'footprint');
    number(light,0,1,'lighting');
    if(p.space==='screen'){
      if(!screen)throw new TypeError('Screen print: screen-space sampling needs pixel coordinates');
      uv=vector(screen,2,-1e6,1e6,'pixel coordinate');
      footprint=1;
    }
    const plates=separate(p,rgb.map(v=>I.illuminate(v,p.lighting,light)));
    const [x,y]=uv.map(v=>I.divide(v,p.spacing)),width=I.divide(footprint,p.spacing);
    const grain=I.grain(x,y,p.grainScale,p.seed,width,p.grain);
    let result=p.paper.map(v=>I.product(v,grain));
    for(const {area,plate:q} of plates){
      const pos=I.plate(x,y,q.angle,q.frequency,...q.offset,width);
      const a=mark(q.shape,pos.x,pos.y,area,pos.z);
      result=result.map((v,i)=>I.blend(v,p.paper[i],q.ink[i],a,q.opacity,q.blend==='overprint'));
    }
    return result.map((v,i)=>I.clamp(I.mix(rgb[i],v,p.strength)));
  }
  function pack(definition){
    const p=prepare(definition);
    if(!p)throw new TypeError('Screen print: expected a recipe');
    if(buffers.has(p))return buffers.get(p);
    const data=new Float32Array(16+16*p.plates.length);
    data.set([...p.paper,p.strength,p.spacing,p.contrast,p.exposure,p.dotGain,p.grain,p.grainScale,
      I.low(p.seed),I.high(p.seed),p.blackGeneration,+(p.space==='screen'),p.plates.length,p.lighting]);
    p.plates.forEach((q,i)=>{
      const {x,y}=I.direction(q.angle);
      data.set([...q.ink,q.opacity,shapes.indexOf(q.shape),channels.indexOf(q.channel),x,y,
        q.frequency,...q.offset,q.gain,q.gamma,...q.range,I.flags(q.blend==='knockout',q.invert,q.enabled)],16+i*16);
    });
    buffers.set(p,data);
    return data;
  }
  return {mark,separate,shade,pack};
}
