import {point,xyz} from './geometry-values.mjs';

export function cloudDetail(I){
  const modes=Object.freeze(['auto','card','impostor','volume','off']);
  const basis=I.basis;
  function compile({ min,max,density,steps }, descriptor={}) {
    if (!descriptor || Object.getPrototypeOf(descriptor)!==Object.prototype ||
        Object.keys(descriptor).some(key=>!['volume','card','resolution','directions','cardYaw'].includes(key)))
      throw new TypeError('Cloud LOD needs volume, card, resolution, directions or cardYaw settings');
    const { volume=[1.35,2.4], card=[4.6,6.8], resolution=64, directions=8, cardYaw=0 } = descriptor;
    if (![volume,card].every(range=>Array.isArray(range)&&range.length===2&&
        Array.from(range).every(Number.isFinite)&&range[0]<range[1]) ||
        volume[0]<1 || volume[1]>card[0])
      throw new RangeError('Cloud LOD distance ranges must be ordered, with volume starting at a radius or farther');
    if (!Number.isInteger(resolution)||resolution<16||resolution>128||
        !Number.isInteger(directions)||directions<4||directions>16||!Number.isFinite(cardYaw))
      throw new RangeError('Cloud LOD needs 16–128 pixels, 4–16 headings, and a finite card yaw');
    const [nearFull,nearEnd]=volume, [farStart,farFull]=card;
    const center=min.map((x,i)=>I.midpoint(x,max[i]));
    const lower=point(min),upper=point(max);
    const radius=I.dist(point(max.map((x,i)=>I.stepSize(min[i],x,2))));
    const step=I.ratio(I.product(2,radius),steps);
    const tiles=new Map();

    function integrate(o,d,start,stop,out,cutRay,counters,shadow){
      const origin=point(o),ray=point(d);
      const {first,last,valid}=I.interval(origin,ray,lower,upper,start,stop,false);
      if(!valid)return false;
      const count=I.sampleCount(steps,first,last,step),length=I.stepSize(first,last,count);
      let optical=0,from=last,to=first,shadowed=0;
      for(let i=0;i<count;i++){
        const edge=I.offset(first,i,length),t=I.center(edge,0,length);
        const occupied=cutRay?.distance(edge,I.offset(edge,1,length))??length;
        if(counters)counters.cloudSamples++;
        const {x,y,z}=I.pointAt(origin,ray,t);
        const mass=I.product(occupied,density(x,y,z));
        if(!mass)continue;
        if(shadow)shadowed=I.shadowed(shadowed,optical,mass,shadow(x,y,z,counters));
        optical=I.offset(optical,1,mass);
        from=Math.min(from,I.offset(t,-.5,length));
        to=I.offset(t,.5,length);
      }
      if(!optical)return false;
      out[0]=optical;out[1]=from;out[2]=to;
      if(shadow)out[3]=I.visibility(shadowed,optical);
      return true;
    }
    function sunShadow(direction,{steps,distance,strength},offset,cutouts){
      const d=point(direction);
      return (x,y,z,counters)=>{
        const p={x,y,z}, reach=I.reach(p,d,lower,upper,distance);
        if(!(reach>0))return 0;
        if(counters)counters.cloudShadowRays=(counters.cloudShadowRays??0)+1;
        const step=I.ratio(reach,steps);
        let optical=0;
        for(let i=0;i<steps&&optical<7;i++){
          const at=I.pointAt(p,d,I.center(0,i,step));
          const gain=cutouts?.gain(...xyz(I.pointAt(at,point(offset),1)))??1;
          if(!gain)continue;
          if(counters)counters.cloudShadowSamples=(counters.cloudShadowSamples??0)+1;
          optical=I.offset(optical,I.product(step,density(at.x,at.y,at.z)),gain);
        }
        return I.product(strength,I.opacity(optical));
      };
    }

    function tile(key,yaw,pitch){
      if(tiles.has(key))return tiles.get(key);
      const {normal,right,up}=basis(yaw,pitch);
      const d=normal.map(n=>-n),hit=[0,0,0];
      const texture=new Float32Array(resolution*resolution*3);
      const axes=[point(center),point(normal),point(right),point(up)];
      for(let j=0;j<resolution;j++)for(let i=0;i<resolution;i++){
        const origin=xyz(I.tileOrigin(...axes,i,j,resolution,radius));
        if(!integrate(origin,d,0,2*radius,hit))continue;
        const index=(j*resolution+i)*3;
        texture[index]=hit[0];
        texture[index+1]=I.product(hit[0],I.difference(hit[1],radius));
        texture[index+2]=I.product(hit[0],I.difference(hit[2],radius));
      }
      tiles.set(key,texture);
      return texture;
    }
    function directional(yaw,pitch){
      return I.tiles(yaw,pitch,directions).map(t=>[tile(t.heading+'/'+t.height,t.yaw,t.pitch),t.weight]);
    }
    function texel(texture,u,v,out){
      out.fill(0);
      for(const {index,scale} of I.taps(u,v,resolution)){
        for(let c=0;c<3;c++)out[c]=I.offset(out[c],texture[index+c],scale);
      }
    }
    function view(eye,parallel,mode,offset,shade,opacity,cutouts,shadow){
      const localEye=I.delta(point(eye),point(offset));
      const delta=I.delta(localEye,point(center));
      const distance=I.ratio(I.dist(delta),radius);
      const weights=Object.freeze(I.weights(mode,distance,nearFull,nearEnd,farStart,farFull));
      const {volume:weightVolume,impostor:weightImpostor,card:weightCard}=weights;
      const [yaw,pitch]=I.angles(parallel?point(parallel):delta);
      const frame=(weightImpostor||weightCard) && basis(yaw,pitch);
      const atlas=weightImpostor ? directional(yaw,pitch) : [];
      const billboard=weightCard && tile('card',cardYaw,0);
      const local=[0,0,0], deltaOrigin=[0,0,0], hit=[0,0,0], sampled=[0,0,0], rgb=[0,0,0];
      // Camera reflections and the primary view each get their own scratch state and projection.
      function trace(origin,dir,start,stop,out,counters) {
        if (counters) counters.cloudTraces++;
        out[0]=out[1]=out[2]=0; out[3]=1;
        if (!(stop>start)) return out;
        for (let c=0;c<3;c++) {
          local[c]=origin[c]-offset[c];
          deltaOrigin[c]=center[c]-local[c];
        }
        const cutRay=cutouts?.ray(origin,dir,start,stop);
        const contribute=(optical,depth,weight,visibility) => {
          const alpha=I.product(I.product(opacity,weight),I.opacity(optical));
          shade(origin,dir,depth,optical,rgb,visibility);
          for (let c=0;c<3;c++) out[c]=I.offset(out[c],alpha,rgb[c]);
          out[3]=I.difference(out[3],alpha);
        };
        if (weightVolume && integrate(local,dir,start,stop,hit,cutRay,counters,shadow))
          contribute(hit[0],I.average(hit[1],hit[2]),weightVolume,hit[3]);
        if (!frame) return out;
        const {valid,d,plane,u,v}=I.uv(point(dir),point(deltaOrigin),point(frame.normal),point(frame.right),point(frame.up),radius,resolution);
        if(!valid)return out;
        const project=(texture,weight)=>{
          texel(texture,u,v,sampled);
          if(!sampled[0])return;
          const {lo,hi,denominator}=I.project(point(sampled),plane,d,start,stop);
          if(hi>lo){
            const length=cutRay?.distance(lo,hi)??I.difference(hi,lo);
            if(length>0)contribute(I.ratio(I.product(sampled[0],length),denominator),I.average(lo,hi),weight);
          }
        };
        if (billboard) project(billboard,weightCard);
        for (const [texture,weight] of atlas) project(texture,I.product(weight,weightImpostor));
        out[3]=I.clamp(out[3]);
        return out;
      }
      const card = weightCard === 1 ? { pixels:billboard, resolution, radius, ...frame,
        center:center.map((n,i)=>n+offset[i]), opacity } : null;
      return { weights, trace, card, horizon: origin => I.offset(radius,1,I.dist(I.delta(I.delta(point(origin),point(offset)),point(center)))) };
    }
    return { view, sunShadow };
  }

  return {compile,modes};
}
