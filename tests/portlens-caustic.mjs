import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/caustic.mjs';
import {installCaustics} from '../web/portlens.mjs';
const {near,report}=suite('Geometric caustic cookies');
const paths=new Set();
installCaustics({ink:key=>{assert.equal(key,'portlens_caustic');return I;},provide(path,fn,{partial}){
  assert(!partial&&!paths.has(path));
  paths.add(path);
  const reference=path.split('.').reduce((v,k)=>v[k],original);
  const config={width:13,height:11,samples:[9,8],period:1,lens:{}};
  for(const options of [config,{...config,width:3,height:1,blur:12},{...config,blur:0,incident:'parallel',lens:{ior:[1.3,1.4,1.5],aperture:'rectangle',tint:[.7,.9,.1]}},
    {...config,lens:{rotation:t=>-.5*t,center:t=>[t*.2,0],front:(x,y)=>.03*(x*x+y*y),
      back:(x,y,t)=>.05*Math.sin(x*4+t)*Math.cos(y*3),aperture:(x,y)=>x<y?.7:.2}}]){
    function run(make){
      const raw=make(options);
      const frame=raw.frame(.25);
      assert.equal(raw.frame(-.75),frame);
      original.LightCookies.invalidate(raw);
      assert.notEqual(raw.frame(.25),frame);
      return [frame.toJSON(),raw.frame(.75).toJSON(),raw.toJSON(),original.LightCookies.prepare(raw,.4).data];
    }
    near(run(reference),run(fn),path,0);
  }
  for(const options of [{},{...config,period:-1},{...config,lens:{front:()=>1}}]){
    let error;
    try{reference(options).frame();}catch(e){error=e;}
    assert(error);
    assert.throws(()=>fn(options).frame(),{name:error.name,message:error.message});
  }
}});
assert.equal(paths.size,3);
report();
