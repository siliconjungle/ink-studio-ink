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
  const unit=(x,y,z)=>xyz(I.unit(x,y,z));
  function blurMap(data,width,height,radius) {
    if (!radius) return data;
    const scratch = new Float64Array(data.length), out = new Float64Array(data.length);
    const weights=I.weights(radius);
    for (let y=0;y<height;y++) for (let x=0;x<width;x++) {
      const at = (y*width+x)*3;
      for (let i=-radius;i<=radius;i++) {
        if (x+i<0 || x+i>=width) continue;
        const w = weights[i+radius];
        for (let c=0;c<3;c++) scratch[at+c] += w*data[at+3*i+c];
      }
    }
    for (let y=0;y<height;y++) for (let x=0;x<width;x++) {
      const at = (y*width+x)*3;
      for (let i=-radius;i<=radius;i++) {
        if (y+i<0 || y+i>=height) continue;
        const w = weights[i+radius];
        for (let c=0;c<3;c++) out[at+c] += w*scratch[at+3*i*width+c];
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
    const [w,h] = size, [nx,ny] = samples, halfX=w/2, halfY=h/2, tx=w*1e-4, ty=h*1e-4;
    const color=tint.slice(), rest=typeof center==='function' ? center : center.slice();
    const image=I.image(focus,angle,width,height,w,h,nx,ny);
    const weight=image.z, exitMin=distance+thickness-sagLimit,exitMax=distance+thickness+sagLimit;
    const isFlat=typeof back!=='function';
    function sag(profile,x,y,time) {
      const z=typeof profile==='function' ? profile(clamp(x,-halfX,halfX),clamp(y,-halfY,halfY),time) : profile;
      check(finite(z) && Math.abs(z)<=sagLimit,'surface sag is outside the declared limit');
      return z;
    }
    function normal(profile,x,y,time) {
      if (typeof profile!=='function') return [0,0,-1];
      const a=clamp(x-tx,-halfX,halfX), b=clamp(x+tx,-halfX,halfX);
      const c=clamp(y-ty,-halfY,halfY), d=clamp(y+ty,-halfY,halfY);
      return unit((sag(profile,b,y,time)-sag(profile,a,y,time))/(b-a),
        (sag(profile,x,d,time)-sag(profile,x,c,time))/(d-c),-1);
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
      const [ox,oy]=origin,pose=I.pose(angle,ox,oy),{px,py}=pose;
      const data=new Float64Array(width*height*3);
      function trace(x,y,z,ray,n0,glass) {
        const entrance=I.refract(point(ray),point(n0),1,glass);
        if(entrance.ray.z<=1e-8)return null;
        let exitZ;
        if (isFlat) exitZ=distance+thickness+back;
        else {
          let lo=exitMin,hi=exitMax;
          for (let i=0;i<13;i++) {
            const mid=(lo+hi)/2, at=I.exitPoint(x,y,z,mid,entrance.ray);
            if (mid < distance+thickness+sag(back,at.x,at.y,time)) lo=mid;
            else hi=mid;
          }
          exitZ=(lo+hi)/2;
        }
        const q=I.exitPoint(x,y,z,exitZ,entrance.ray);
        if(!coverage(q.x,q.y,time))return null;
        const exit=I.refract(entrance.ray,point(normal(back,q.x,q.y,time)),glass,1);
        return exit.ray.z<=1e-8?null:I.focus(q,focus,exit,entrance.transmission);
      }
      function deposit(hit,amount,channel){
        if(!hit)return;
        for(const {index,amount:q} of I.deposit(hit,amount,pose,ox,oy,image,width,height)){
          if(dispersion)data[index+channel]+=q*color[channel];
          else for(let c=0;c<3;c++)data[index+c]+=q*color[c];
        }
      }

      for (let row=0;row<ny;row++) for (let col=0;col<nx;col++) {
        const x=I.sample(col,nx,w), y=I.sample(row,ny,h), open=coverage(x,y,time);
        if (!open) continue;
        const z=distance+sag(front,x,y,time), ray=incident==='point' ? unit(x-px,y-py,z) : [0,0,1];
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
