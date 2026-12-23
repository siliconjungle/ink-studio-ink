import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as visibility} from '../build/portcurve/visibility.mjs';
import {functions as bands} from '../build/portcurve/bands.mjs';
import {installVisibility} from '../web/portcurve.mjs';

const {near,report,random}=suite('visibility, clearance, sweep and height fitting');
const ref=original.KIT.procedural.routes,api={},seen=new Set();
installVisibility({ink:k=>({portcurve_visibility:visibility,portcurve_bands:bands})[k],
  load:key=>key.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){
    assert(path.startsWith('KIT.procedural.routes.'));
    const k=path.split('.').pop();
    assert(!api[k]);
    assert.equal(fn.length,ref[k].length);
    api[k]=fn;
  }});
function check(k,...args){
  const inspect=result=>{
    if(result?.closest)return [result.heights,result.closest([0,0]),result.closest([5,-4])];
    if(result?.route){
      const {route,...other}=result;
      return {...other,length:route.length,points:route.points};
    }
    return result;
  };
  near(inspect(ref[k](...args)),inspect(api[k](...args)),k,0);
  seen.add(k);
}
const a=[0,0,0],b=[6,.4,0],ring=[[2,-1],[4,-1],[4,1],[2,1]],guide=[[0,0],[3,.5],[6,0]];
const prisms=[{ring,min:-.6,max:.7}],section={halfWidth:.3,above:.4,below:.1,spacing:.35};
for(const maxTests of [1,350000]){
  check('visibility',a,b,[ring],{maxTests});
  check('guideElevation',guide,0,.2,prisms,{maxTests});
  check('guideVisibility',guide,[ring],{maxTests});
  check('prismVisibility',a,b,prisms,{maxTests});
  check('elevationProfile',6,0,.4,[{from:2,to:4,min:-.3,max:.6}],{maxTests});
  check('spline',ref.polyline([a,[1,0,1],[2,1,2],b]),{maxTests});
}
check('visibility',a,b,[],{domain:{clearance:x=>x-3}});
check('spline',ref.polyline([a,[2,1,2],b]),{height:()=>0,maxDeviation:.1});
for(const maxSamples of [1,10000]){
  for(const clearance of [()=>1,([x])=>3-x]){
    check('sweep',a,b,{...section,clearance,maxSamples});
    check('sweepPath',[a,[1,.5,2],b],{...section,clearance,maxSamples});
  }
  check('sectionHeightBands',guide,{...section,maxSamples,minHeight:-2,maxHeight:2,clearHeights:(x,z)=>[z-1,x+1]});
}
check('profileSection',[[-2,-2],[8,-2],[8,2],[-2,2]],guide[0],guide[1],
  {...section,minHeight:-3,maxHeight:3,maxGrade:.4,project:([x,y])=>[x,y]});
for(let i=0;i<100;i++){
  const input=Array.from({length:2+i},(_,j)=>({at:j*.75,min:random()-.8,max:random()+.3,
    keep:random()<.15,preferred:random()*3-1}));
  check('fitHeightBands',input,{maxGrade:i%4,maxPoints:i%3?256:2});
}
check('fitHeightBands',[{at:1,min:3,max:4},{at:2,min:-1,max:0}],{maxGrade:0});
check('fitHeightBands',[{at:1,min:3,max:2},{at:2,min:2,max:2}],{maxGrade:1});
const path=[[0,0],[2,0],[3,1]],settings={occupiedHalfWidth:.3,halfWidth:.25};
for(const end of [[0,0],[-3,4],[3,-2]]){
  check('fitReturn',path,end,settings);
  check('fitReturn',path,end,{...settings,obstacles:[ring]});
  check('fitReturn',path,end,{...settings,endApproach:[end,[end[0]+1,end[1]]],maxLength:2});
}
for(const key of Object.keys(api)){
  assert.throws(()=>ref[key](),e=>{assert.throws(()=>api[key](),{message:e.message});return true;});
}
assert.equal(seen.size,12);
assert.deepEqual(seen,new Set(Object.keys(api)));
report();
