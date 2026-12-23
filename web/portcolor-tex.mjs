import {numberValue as number} from './numeric-values.mjs';
const triple=v=>[+v[0],+v[1],+v[2]];

export function textures(I,V){
  return {
    noise:(scale,oct)=>(x,y,z)=>number(I.noise(+x,+y,+z,+scale,+(oct||3))),
    white:seed=>(x,y,z)=>number(I.white(+x,+y,+z,+(seed||0))),
    checker:scale=>(x,y,z)=>number(I.checker(+x,+y,+z,+scale)),
    brick(w,h,options){
      const {mortar=.08,offset=.5,dir}=options||{};
      return (x,y,z)=>number(I.brick(+x,+y,+z,+w,+h,+mortar,+offset,dir==='z'));
    },
    wave(scale,options){
      const dir=options?.dir||[0,1,0],warp=options?.warp||0,sharp=options?.sharp||0;
      return (x,y,z)=>number(I.wave(+x,+y,+z,triple(dir),+scale,+warp,+sharp));
    },
    voronoi(scale,options){
      const {jitter=1,seed,out}=options||{};
      return (x,y,z)=>{
        const result=V.voronoi(+x,+y,+z,+scale,+jitter,+(seed||0),typeof out==='string'?out:'f1');
        if(!result.length)throw new TypeError("Cannot read properties of null (reading '0')");
        return number(result[0]);
      };
    },
    gradient(a,b){
      const d=I.direction(triple(a),triple(b)).map(number);
      return (x,y,z)=>number(I.gradient([+x,+y,+z],triple(a),d));
    },
    range:(f,a,b,c,d)=>(x,y,z,A)=>number(I.remap(+f(x,y,z,A),+a,+b,+c,+d)),
    curve:(f,pts)=>(x,y,z,A)=>{
      const v=f(x,y,z,A);
      if(!pts.length)throw new TypeError("Cannot read properties of undefined (reading '0')");
      return number(I.curve(+v,Array.from(pts,p=>[+p[0],+p[1]])));
    },
    step:(f,edges)=>(x,y,z,A)=>I.step(+f(x,y,z,A),Array.from(edges,Number))
  };
}

export function installTextures({ink,provide}){
  const api=textures(ink('portcolor_tex'),ink('portcolor_voronoi'));
  for(const [key,fn] of Object.entries(api))provide('KIT.tex.'+key,fn);
}
