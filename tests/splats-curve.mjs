import assert from 'node:assert/strict';
import {functions as G} from '../build/splats/curve.mjs';
import {functions as I} from '../build/splats/strands.mjs';
import {original,suite} from './geometry-reference.mjs';
import {installCurve} from '../web/splats-curve.mjs';
const {near,calls,vec,random,report}=suite('Curve carriers, projected coverage, strand lighting and subdivision');
const {renderKernel:A,subdivision:S}=original.KIT.curveSplats,B={},T={};
installCurve({ink:name=>name==='splats_curve'?G:I,original:p=>p.split('.').reduce((v,k)=>v[k],original),
  provide(path,fn){const [, ,group,key]=path.split('.');(group==='renderKernel'?B:T)[key]=fn;}});
const check=calls(A,B),sub=calls(S,T);
const camera={view:[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],width:240,height:200,near:.01,focal:150};
const origin=[0,0,0],axis=[1,0,0],center=[0,0,-3],normal=[0,1,0];
const timing=new Float64Array([1,.2,.8,1,1.5,-1,0,0]);
const trail={lifetime:1,width:{sample:({u})=>1-u},fade:{sample:({age})=>1-age}};
const state={start:.3,end:.7,width:.9,opacity:.8};
for(const time of [0,1,1.1,1.25,2.1,3])check('timeWindow',timing,0,state,trail,time);
const window=check('timeWindow',timing,0,state,undefined,1);
const clips=[{point:[-.7,0,-3],normal:axis},{point:[.7,0,-3],normal:[-1,0,0]}];
const write=api=>{
  const out=new Float32Array(24).fill(1);
  api.writeClips(out,1,center,clips);
  return out;
};
near(write(A),write(B));
check('clipPlanes',write(A),1,center,2);
check('emissionAt',new Float32Array([0,1,2,3]),0);
assert.throws(()=>B.tag(0,'hard',0),RangeError);
for(const section of [0,1,2])for(const edge of ['hard','soft','beta']){
  const tag=check('tag',section,edge,3);
  const span=check('carrier',[-1,0,-3],[1,0,-3],.16,section?{major:normal,aspect:.6}:null);
  const row=Float32Array.from([...center,.8,...span.covariance.slice(0,3),12,...span.covariance.slice(3),0,.16,span.half,.6,tag]);
  check('isRow',row,0);
  check('spanShape',row,0,1);
  check('roundSpan',row,0,1,center);
  check('timedCarrier',row,0,1,window);
  const join=api=>{const data=Float32Array.from([...row,...row]);api.joinGroups(data,0,2,()=>5);return data;};
  near(join(A),join(B));
  for(const planes of [null,clips]){
    const strand=check('prepare',row,0,center,1,.8,camera,planes,null,null,null,true);
    assert.ok(strand);
    const rayAt=(x,y)=>({origin:[x,y,0],direction:[0,0,-1],axial:1});
    for(let i=-15;i<=15;i++){
      const ray=rayAt(i*.1,i*.015);
      check('sample',strand,ray,.01,true,true,true,true);
      check('sampleAt',strand,rayAt,i*.1,.02,.01,true,true,true,true);
    }
    check('sample',strand,{origin:[-2,0,-3],direction:axis,axial:1},.01,true,true,true,true);
    for(let j=0;j<15;j++){
      const x=random()-.5,y=.08*(random()-.5),d=Math.hypot(x,y,1);
      check('sample',strand,{origin,direction:[x/d,y/d,-1/d],axial:1/d},.01,true,true,true,true);
    }
  }
}
for(let i=0;i<40;i++){
  const from=vec(),to=vec();
  const d=to.map((v,j)=>v-from[j]),len=Math.hypot(...d);
  const major=[d[1],-d[0],0].map(v=>v/Math.hypot(d[0],d[1]));
  const aspect=.2+.7*random(),radius=len*.12;
  const {center,half,covariance:c}=check('carrier',from,to,radius,{major,aspect});
  const row=Float32Array.from([...center,.8,...c.slice(0,3),0,...c.slice(3),0,radius,half,aspect,A.tag(1,'soft')]);
  check('spanShape',row,0,1.2);
  check('timedCarrier',row,0,.67,window);
}
for(let i=0;i<50;i++){
  const normal=i%7?vec():null,view=vec(),sun=i%2?{direction:vec(),intensity:random()}:undefined;
  check('specular',random(),normal,view,sun);
  const profile=check('lightingAt',new Float32Array([1+random(),...vec(4),0x123456,0xfedcba]),0,random(),sun);
  const run=api=>{const out=[];api.directional(profile,axis,normal,view,out,.8);return out;};
  near(run(A),run(B),'directional');
}
sub('prepare',true);
sub('prepare',{pixels:.5});
sub('viewPlane',camera.view,{at:center,normal,bias:.3});
const world={count:5,data:new Float32Array(80),curveStations:new Float64Array(35)};
for(let i=0;i<5;i++){
  const x=i*.5-1;
  const {covariance:c}=A.carrier([x-.25,0,-3],[x+.25,0,-3],.05);
  world.data.set([x,0,-3,.9,...c.slice(0,3),0,...c.slice(3),0,.05,.25,1,A.tag(0,'soft')],i*16);
  world.curveStations.set([1,i,i+1,5,1,0,0],i*7);
}
const project=api=>{
  const {stats,hidden,geometry}=api.frame(world,camera,api.prepare(true));
  return {stats,hidden:[...hidden],geometry:[...geometry]};
};
near(project(S),project(T));
report();
