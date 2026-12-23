// GeometricCaustics callback profiles, map storage and frame cache.
import {point,xyz} from './geometry-values.mjs';
const geometricKey=Symbol.for('ink-studio.geometric-light-cookie');
export function caustics(I){
  const finite = Number.isFinite;
  const positive = (n,hi) => finite(n) && n>0 && n<=hi;
  const integer = (n,lo,hi) => Number.isSafeInteger(n) && n>=lo && n<=hi;
  const list = (p,n,valid) => Array.isArray(p) && p.length===n && Array.from(p).every(valid);
  const clamp = (n,lo=0,hi=1) => Math.max(lo,Math.min(hi,n));
  const check = (ok,message) => { if (!ok) throw new RangeError('Geometric caustic: '+message); };
  function blurMap(data,width,height,radius) {
    if (!radius) return data;
    const scratch = new Float64Array(data.length), out = new Float64Array(data.length);
    const weights=I.weights(radius);
    const stride=width*3;
    for(let y=0;y<height;y++){
      const row=Array.from(data.subarray(y*stride,(y+1)*stride));
      scratch.set(I.blurLine(row,weights,radius),y*stride);
    }
    for(let x=0;x<width;x++){
      const column=[];
      for(let j=x*3;j<data.length;j+=stride)column.push(scratch[j],scratch[j+1],scratch[j+2]);
      const filtered=I.blurLine(column,weights,radius);
      for(let j=x*3,k=0;j<data.length;j+=stride,k+=3){
        out[j]=filtered[k];out[j+1]=filtered[k+1];out[j+2]=filtered[k+2];
      }
    }
    return out;
  }

  function compile({width,height,angle,focus,samples=[128,128],exposure=1,blur=2,incident='point',lens}={}) {
    check(integer(width,1,512) && integer(height,1,512) && width*height<=131072 &&
      finite(angle) && angle>=.01 && angle<90 && positive(focus,1e5) && positive(exposure,200) &&
      list(samples,2,n=>integer(n,2,512)) && samples[0]*samples[1]<=65536 && integer(blur,0,12) &&
      ['point','parallel'].includes(incident) && lens && typeof lens==='object','invalid map dimensions or projection controls');
    const {size=[1,1],distance=1,thickness=.32,sagLimit=thickness*.45,front=0,back=0,ior=1.5,
      aperture='ellipse',tint=[1,1,1],rotation=0,center=[0,0]} = lens;
    const shape = f => typeof f==='function' || finite(f) && Math.abs(f)<=sagLimit;
    const dispersion = Array.isArray(ior), indices = dispersion ? ior.slice() : [ior];
    check(list(size,2,n=>positive(n,1e3) && n>=1e-4) && positive(distance,1e4) && distance>=1e-4 &&
      positive(thickness,1e3) && thickness>=1e-4 &&
      positive(sagLimit,Math.min(distance*.9,thickness*.49999)) && focus>distance+thickness+sagLimit &&
      shape(front) && shape(back) && list(indices,dispersion ? 3 : 1,n=>finite(n) && n>=1 && n<=4) &&
      (['ellipse','rectangle'].includes(aperture) || typeof aperture==='function') &&
      list(tint,3,n=>finite(n) && n>=0 && n<=1) &&
      (typeof center==='function' || list(center,2,n=>finite(n) && Math.abs(n)<=1e4)) &&
      (typeof rotation==='function' || finite(rotation)), 'invalid lens, aperture, refractive index or focus distance');
    const [w,h] = size, [nx,ny] = samples, halfX=w/2, halfY=h/2;
    const color=tint.slice(), rest=typeof center==='function' ? center : center.slice();
    const image=I.image(focus,angle,width,height,w,h,nx,ny);
    const weight=image.z,backPlane=distance+thickness;
    const initial=I.start(backPlane,sagLimit,typeof back!=='function',typeof back==='function'?0:back);
    function sag(profile,x,y,time) {
      const z=typeof profile==='function' ? profile(clamp(x,-halfX,halfX),clamp(y,-halfY,halfY),time) : profile;
      check(finite(z) && Math.abs(z)<=sagLimit,'surface sag is outside the declared limit');
      return z;
    }
    function normal(profile,x,y,time) {
      if (typeof profile!=='function') return [0,0,-1];
      const taps=I.stencil(x,y,w,h);
      const values=taps.map(t=>sag(profile,t.x,t.y,time));
      return xyz(I.surface(...values,taps[0].z,taps[2].z));
    }
    function coverage(x,y,time) {
      if(!I.coverage(x,y,halfX,halfY,aperture==='ellipse'))return 0;
      if(typeof aperture!=='function')return 1;
      const n=aperture(x,y,time);
      check(finite(n) && n>=0 && n<=1,'aperture must return coverage from zero to one');
      return n;
    }

    return function bake(time) {
      const angle=typeof rotation==='function' ? rotation(time) : rotation;
      const origin=typeof rest==='function' ? rest(time) : rest;
      check(finite(time) && finite(angle) && list(origin,2,n=>finite(n) && Math.abs(n)<=1e4),'invalid lens pose');
      const [ox,oy]=origin,pose=I.pose(angle,ox,oy);
      const data=new Float64Array(width*height*3);
      function trace(x,y,z,ray,n0,glass) {
        const entrance=I.refract(point(ray),point(n0),1,glass);
        if(entrance.ray.z<=1e-8)return null;
        let state=initial;
        while(state.remaining){
          const at=I.exitPoint(x,y,z,state.mid,entrance.ray);
          state=I.refine(state,backPlane,sag(back,at.x,at.y,time));
        }
        const q=I.exitPoint(x,y,z,state.mid,entrance.ray);
        if(!coverage(q.x,q.y,time))return null;
        const exit=I.refract(entrance.ray,point(normal(back,q.x,q.y,time)),glass,1);
        return exit.ray.z<=1e-8?null:I.focus(q,focus,exit,entrance.transmission);
      }
      function deposit(hit,amount,channel){
        if(!hit)return;
        for(const {index,amount:q} of I.deposit(hit,amount,pose,ox,oy,image,width,height)){
          const rgb={x:data[index],y:data[index+1],z:data[index+2]};
          data.set(xyz(I.accumulate(rgb,point(color),q,dispersion?channel:-1)),index);
        }
      }

      for (let row=0;row<ny;row++) for (let col=0;col<nx;col++) {
        const x=I.sample(col,nx,w), y=I.sample(row,ny,h), open=coverage(x,y,time);
        if (!open) continue;
        const z=distance+sag(front,x,y,time), ray=xyz(I.incident({x,y,z},pose,incident==='point'));
        const n0=normal(front,x,y,time), amount=I.weight(weight,open,ray[2],incident==='point');
        for (let c=0;c<indices.length;c++) deposit(trace(x,y,z,ray,n0,indices[c]),amount,c);
      }
      const filtered=blurMap(data,width,height,blur);
      return Uint8Array.from(filtered,q=>I.expose(q,exposure));
    };
  }
  function geometric({ width = 128, height = 128, angle = 24, focus = 5, lens, samples, exposure, blur, incident,
    filter = 'linear', period, ...projection } = {}) {
    const check=(ok,message)=>{if(!ok)throw new RangeError('Light cookie: '+message);};
    check(['nearest','linear'].includes(filter) && (period === undefined || Number.isFinite(period) && period > 0),
      'invalid geometric filter or period');
    const bake = compile({width,height,angle,focus,lens,samples,exposure,blur,incident});
    let lastTime, lastFrame;
    const settings = { ...projection,width,height,angle,filter };
    function frame(time = 0) {
      check(Number.isFinite(time),'geometric cookies need a finite time');
      const t = period === undefined ? time : I.period(time,period);
      if (lastFrame && t===lastTime) return lastFrame;
      const rgb = bake(t);
      lastFrame = Object.freeze({ ...settings,rgb,toJSON:()=>({ ...settings,rgb:Array.from(rgb) }) });
      lastTime = t;
      return lastFrame;
    }
    const generator = Object.freeze({ frame,invalidate() { lastFrame=undefined; } });
    return Object.freeze({ ...settings,frame,toJSON:()=>frame().toJSON(),[geometricKey]:generator });
  }
  return geometric;
}
