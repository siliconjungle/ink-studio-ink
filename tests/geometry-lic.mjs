import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {fieldViews} from '../web/geometry-views.mjs';
import {convolution} from '../web/geometry-lic.mjs';
import * as L from '../build/geometry/lic.mjs';
import {functions as V} from '../build/geometry/views.mjs';

const {near,random,report}=suite('Line integral convolution, masked corners, animated kernels and projected sources');
const {fieldViews:A,procedural:P}=original.KIT;
const create=module=>fieldViews(V,P.data,null,A,convolution(module));
const B=create(L);
const bounds={min:[-1,-1,-1],max:[1,1,1]};
const flow=(x,y,z)=>z<-.92?null:[.2-z,.1+y,x-.2];
function replay(options,sampler=flow,api=B){
  function compute(views){
    const log=[];
    const field=views.source({type:'vec3',units:'m/s',bounds,sample(...p){log.push(['v',...p]);return sampler(...p);}});
    const texture=options.texture&&((u,v)=>{log.push(['t',u,v]);return options.texture(u,v);});
    const mask=options.mask&&((...p)=>{log.push(['m',...p]);return options.mask(...p);});
    const raster=views.lic(field,{counts:[17,13],...options,texture,mask});
    assert.ok(Object.isFrozen(raster)&&Object.isFrozen(raster.values));
    const {sample,source,...state}=raster;
    return {sample,source,state,log};
  }
  const a=compute(A),b=compute(api);
  near(a.log,b.log,'sampling order');
  near(a.state,b.state,'raster');
  const [w,h]=a.state.frame.size;
  for(const channel of ['grain','speed']){
    for(const [u,v] of [[0,0],[w,h],[0,h],[w,0],[w/2,h/2],[NaN,0],[-.2,h],[.1,Infinity],
      ...Array.from({length:48},()=>[w*random(),h*random()])]){
      near(a.sample(u,v,channel),b.sample(u,v,channel),'raster lookup');
    }
    for(const config of [undefined,{bounds,project:([x,y,z])=>y<0?null:[x+1,z+1]}]){
      const x=a.source(channel,config),y=b.source(channel,config);
      near(x.bounds,y.bounds,'source bounds');
      near(x.units,y.units,'source units');
      for(const p of [[0,0,0],[-1,0,-1],[.2,0,.8],[1,0,1],[0,.5,0],[0,-.25,0],x.bounds.max,x.bounds.min])
        near(x.sample(...p),y.sample(...p),'world lookup');
    }
  }
}
replay({});
replay({kernel:'box',seed:-91,grain:.32,length:.713,step:.06,mask:(x,y,z)=>x*z>.01});
replay({kernel:'tent',seed:0xffffffff,motion:{wavelength:.134,phase:-.23},texture:(u,v)=>(u+v)/4,
  mask:(x,y,z)=>Math.abs(x)>.11||Math.abs(z)<.22});
replay({counts:[16,16],kernel:'box',mask:(x,y,z)=>x*z>=0,texture:(x,z)=>x<1?0:1},()=>[1,0,1]);
replay({counts:[8,11],plane:{origin:[-.8,0,-.8],u:[1,0,0],v:[1e-7,0,1],size:[1.5,1.45]},
  motion:{wavelength:.7,phase:2.53},grain:1e-6});
replay({counts:[1,1],step:2},()=>[0,0,0],create({functions:L.functions}));
replay({counts:[4,2],mask:()=>false});
replay({counts:[12,12],seed:18,length:.32},(x,y,z)=>[-z,y,x]);
replay({counts:[31,19],seed:-4,length:.21,texture:(u,v)=>u*v/4},()=>[-.12,0,.32]);
replay({counts:[5,7],plane:{origin:[-2,0,-2],u:[1,0,0],v:[0,0,1],size:[4,4]},mask:()=>true});
// Guard the boundary cost on the dense path. Constructing a raster must
// neither bind a lookup nor dispatch an Ink function for each input pixel.
{
  const calls={};
  const tracked=functions=>new Proxy({}, {get(_,name){
    return (...args)=>{calls[name]=(calls[name]??0)+1;return functions[name](...args);};
  }});
  const measured=fieldViews(tracked(V),P.data,null,A,convolution({functions:tracked(L.functions),
    get compiledValues(){assert.fail('unexpected eager LIC lookup');}}));
  const field=measured.source({bounds,type:'vec3',sample:(x,y,z)=>[-z,y,x]});
  const view=measured.lic(field,{counts:[33,19],length:.3});
  assert.equal(view.values.length,627);
  assert.equal(calls.sites,2);
  assert.equal(calls.convolve,1);
  assert.equal(calls.clip,undefined);
  assert.equal(calls.project,undefined);
}
function reject(fn){
  let error;
  try{fn(A);}catch(e){error=e;}
  assert.ok(error);
  assert.throws(()=>fn(B),{name:error.name,message:error.message});
}
function test(api,options){
  const field=api.source({type:'vec3',bounds,sample:flow});
  return api.lic(field,{counts:[2,2],...options});
}
for(const options of [{grain:0},{seed:2**32},{kernel:'other'},{texture:()=>NaN},{texture:()=>1.1},
  {length:1000},{length:1,step:1e-12},{motion:{wavelength:0}},{maxWork:2},{minSpeed:-1}])
  reject(api=>test(api,options));
reject(api=>test(api).sample(0,0,'other'));
reject(api=>test(api).source('speed',{project:()=>[0,0]}));
for(const api of [A,B]){
  let velocity=0,texture=0;
  const field=api.source({type:'vec3',bounds,sample(){
    velocity++;
    return [Number.MAX_VALUE,0,Number.MAX_VALUE];
  }});
  assert.throws(()=>api.lic(field,{counts:[8,8],texture(){texture++;return .5;}}),/finite projected velocity/);
  assert.equal(velocity,1);
  assert.equal(texture,1);
}
report();
