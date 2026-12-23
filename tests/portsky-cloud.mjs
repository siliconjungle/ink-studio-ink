import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portsky/cloud.mjs';
import {installClouds} from '../web/portsky.mjs';

const {near,report}=suite('clouds');
const load=path=>path.split('.').reduce((o,k)=>o[k],original);
const actual={},registered=new Set();
installClouds({ink:name=>{assert.equal(name,'portsky_cloud');return I;},load,provide(path,fn){
  assert.equal(typeof load(path),'function');
  const key=path.split('.').at(-1);
  if(actual[key])assert.equal(actual[key],fn);
  actual[key]=fn;
  registered.add(path);
}});
assert.equal(registered.size,6);
const bounds={min:[-5,-4],max:[5,4]},resolution=[6,5];
const base={bounds,resolution,height:3,velocity:[.2,-.3],coverage:(x,z)=>.6+.03*x-.04*z};
const lod={resolution:16,directions:4};
const sun=[.1,.8,.2];
const rays=[[0,1,0],[.2,.85,.3],[0,-1,0],[1,0,0],[0,0,1]];
function capture(api,name,args,mode,shadows=false){
  const program=api[name](...args);
  assert.equal(api.compile(program),program);
  assert(Object.isFrozen(program));
  const shadow={strength:.6,softness:.9,direction:sun};
  const frame=program.frame(1.3,shadow,sun,undefined,mode,()=>[.04,.02,.01],undefined,undefined,shadows);
  const values=[frame.visible,!!frame.view];
  for(const [x,z] of [[0,0],[-4.7,2],[1.2,-1.1],[9,-7],[NaN,1]]){
    values.push(frame.coverage(x,z),frame.shadow(x,0,z),frame.shadow(x,5,z));
  }
  const counters={cloudTraces:0,cloudSamples:0},origin=[0,0,0];
  for(const ray of rays){
    const out=[.2,.3,.4],signal=[-1];
    assert.equal(frame.paint(origin,ray,out,()=>[.2,.1,0],signal,counters),out);
    values.push(out,signal);
  }
  if(frame.view){
    const eye=[1,2,-15],v=frame.view(eye,null);
    values.push(v.weights,v.horizon(eye));
    if(v.card){
      const {pixels,lighting,...meta}=v.card;
      values.push(Array.from(pixels),meta,lighting&&Array.from(lighting.cells));
    }
    for(const ray of rays){
      const out=new Float64Array(4);
      assert.equal(v.trace(eye,ray,0,100,out,counters),out);
      values.push(out);
    }
  }
  return [...values,counters];
}
function compare(api,name,args,mode,shadow){
  assert.equal(actual[name].length,api[name].length);
  near(capture(api,name,args,mode,shadow),capture(actual,name,args,mode,shadow),name+' '+mode,0);
}
for(const api of [original.CloudField,original.KIT.clouds]){
  for(const [name,args] of [['compile',[null]],['compile',[{...base,resolution:[1,4]}]],['compile',[{...base,coverage:[0]}]],
    ['recipe',['bad']],['recipe',['cirrus',{seed:NaN}]],['asset',[base]],['asset',[{...base,thickness:1},{resolution:4}]]]){
    assert.throws(()=>api[name](...args),e=>{
      assert.throws(()=>actual[name](...args),{name:e.name,message:e.message});
      return true;
    });
  }
  compare(api,'compile',[base]);
  compare(api,'compile',[{...base,repeat:true,thickness:2,lighting:{}}]);
  compare(api,'compile',[{...base,coverage:new Float32Array(30).fill(.5),visible:false}]);
  for(const kind of ['cirrus','coastal-stratus','cumulus','storm-front']){
    compare(api,'recipe',[kind,{bounds,resolution,seed:-43,shape:{heading:.2,scale:3},height:4}]);
  }
  compare(api,'asset',[{...base,thickness:2,lighting:{}},lod],'volume',true);
}
for(const mode of ['auto','impostor','card','volume','off']){
  compare(original.CloudField,'asset',[{...base,thickness:2,lighting:{}},lod],mode);
}
const shaped={field:{bounds:{min:[-2,1,-2],max:[2,5,2]},sample:()=>.5},densityResolution:[4,4,4],resolution,lod};
compare(original.CloudField,'compile',[shaped],'volume');
const mask={gain:()=>.7,ray:()=>({distance:(a,b)=>(b-a)*.7})};
for(const opts of [base,{...base,thickness:2},{...base,thickness:3,lod}]){
  function painted(api){
    const p=api.compile(opts);
    const f=p.frame(.2,{strength:.8,softness:.5},sun,[1,-1],undefined,null,mask,x=>x*.4);
    const out=[.3,.1,0];
    const signal=[];
    return [f.shadow(0,0,0),f.paint([0,0,0],[0,1,0],out,null,signal),signal];
  }
  near(painted(original.CloudField),painted(actual),'cutouts and edge',0);
}
report();
