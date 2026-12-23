import {point,xyz} from './geometry-values.mjs';

export function engraving(I,source,print){
  function unit(v,key){
    if(!(Array.isArray(v)||ArrayBuffer.isView(v))||v.length!==3)throw new TypeError('Engraving: invalid '+key);
    const a=point(Array.from(v,x=>{
      if(!Number.isFinite(x)||x< -1e6||x>1e6)throw new RangeError('Engraving: invalid '+key);
      return x;
    }));
    const l=I.length3(a);
    if(l<1e-8)throw new RangeError('Engraving: axis must be nonzero');
    return I.normalize(a,l);
  }
  function light(value){return xyz(unit(value,'light'));}
  function coordinates(p,position){
    const q=position.map((v,i)=>I.delta(v,p.origin[i]));
    const mode=['plane','cylinder','sphere'].indexOf(p.projection);
    if(mode<0)return q;
    const {x,y}=I.project(point(q),point(p.along),point(p.across),p.radius??1,mode);
    return [x,y];
  }
  function darkness(p,v){return I.darkness(v,p.contrast,p.bias,p.density);}
  function sample(definition,u,v,value,footprint=0){
    const p=source.prepare(definition);
    if(!p)return 0;
    if(![u,v,value,footprint].every(Number.isFinite))throw new TypeError('Engraving: sample must be finite');
    if(footprint<0)throw new RangeError('Engraving: footprint must be nonnegative');
    const {levels}=source.maps(p),tones=I.tones(darkness(p,value));
    const lod=I.mip(footprint,p.resolution,p.scale,p.lodBias);
    function read(i){
      const {size,data}=levels[i],x=I.texel(u,p.scale,size),y=I.texel(v,p.scale,size);
      const at=(t,a,b)=>data[I.index(t,size,a,b)];
      const layer=t=>I.bilinear(at(t,x.x,y.x),at(t,x.y,y.x),at(t,x.x,y.y),at(t,x.y,y.y),x.z,y.z);
      return I.mix(layer(tones.x),layer(tones.y),tones.z);
    }
    const means=levels[2].means;
    return I.filtered(lod,read(lod.x),read(lod.y),I.mix(means[tones.x],means[tones.y],tones.z));
  }
  function shade(definition,position,normal,rgb,options={}){
    const {light=[-0.45,0.8,0.55],visibility=1,footprint=0,restNormal=normal,screen}=options;
    const p=source.prepare(definition);
    if(!p)return rgb;
    // Brush charts use a private coverage service owned by the original renderer.
    if(p.brushwork)return source.shade(p,position,normal,rgb,options);
    const nd=I.facing(unit(normal,'normal'),unit(light,'light'));
    const lit=I.delta(1,I.clamp(I.lighting(p.ambient,nd,I.clamp(visibility))));
    const tone=I.tone(lit,point(rgb),p.tone==='normal'?0:p.tone==='luminance'?1:2);
    const uv=coordinates(p,position);
    function triplanar(visit){
      const w=restNormal.map(n=>I.weight(n)),sum=w.reduce((a,b)=>I.add(a,b),0)||1;
      for(let i=0;i<3;i++){
        const ratio=I.divide(w[i],sum);
        if(ratio>0.001)visit(uv[(i+1)%3],uv[(i+2)%3],ratio,w[i],sum);
      }
    }
    if(p.screenPrint){
      if(!p.screenPrint.strength)return rgb;
      const render=(u,v)=>print.shade(p.screenPrint,[u,v],rgb.map(x=>I.clamp(x)),
        {footprint,screen,light:I.delta(1,lit)});
      if(p.screenPrint.space==='screen'||p.projection!=='triplanar')return render(uv[0],uv[1]);
      const out=[0,0,0];
      triplanar((u,v,ratio,w,sum)=>render(u,v).forEach((c,i)=>{out[i]=I.add(out[i],I.divide(I.product(c,w),sum));}));
      return out;
    }
    let ink=0;
    if(p.projection==='triplanar'){
      triplanar((u,v,ratio)=>{ink=I.add(ink,I.product(ratio,sample(p,u,v,tone,footprint)));});
    }else ink=sample(p,uv[0],uv[1],tone,footprint);
    return rgb.map((v,i)=>I.mix(v,I.mix(p.paper[i],p.ink[i],ink),p.strength));
  }
  return {light,coordinates,sample,shade};
}
