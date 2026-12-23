import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/drivers.mjs';
import {drivers,detail} from '../web/splats-drivers.mjs';
const {near,vec,report}=suite('Retained knot drivers and curve coverage decisions');
const {drivers:A,strandLod:L,renderKernel:R}=original.KIT.curveSplats,B=drivers(I);
const load=p=>p.split('.').reduce((v,k)=>v[k],original);
const M=detail(I,load);
const rest={points:[vec(),vec(),vec()],up:[0,1,0],normals:[vec(),vec(),vec()],autoClosed:true,uvs:[[0,0],[1,0],[1,1]],offsets:[1,0,-.2]};
const sample=(name,args,ctx)=>near(A[name](...args)(rest,ctx),B[name](...args)(rest,ctx),name);
for(let i=0;i<30;i++){
  const bones=Float32Array.from(i?vec(24):Array(24).fill(0));
  sample('bones',[[0,{bone:1,second:0,weight:.25}]],{bones});
  sample('bones',[['left','right']],{stage:{rig:{names:['left','right'],M:bones}}});
  sample('sockets',[[vec(),{socket:'pin',entity:'a',offset:vec()}]],{query:{frame:()=>({point:rest.points[0],rotation:bones})}});
  sample('xpbd',[{positions:vec(9),broken:[true]},[2,0],{links:[null,0]}]);
  sample('chart',[{sample:([x,y])=>({p:[x,y,1],n:[0,1,x]}),intact:([x])=>x<.75}]);
}
assert.throws(()=>B.bones([0,1])(rest,{}),RangeError);
assert.throws(()=>B.chart({})(rest),RangeError);
const world={data:new Float32Array(48),count:3,curveStations:new Float64Array(21)};
const group={object:'rope',part:'end',proxy:[0,1],detail:[[1,3]],opacity:.7,coverage:{width:[.4,1.2],spacing:[.1,.7]}};
world.curveLod=[{aggregate:group}];
for(let i=0;i<3;i++){
  const x=i===0?0:i-1.5,y=i?.01:0,h=i?.5:1;
  const {covariance:c}=R.carrier([x-h,y,-4],[x+h,y,-4],.02);
  world.data.set([x,y,-4,.8,...c.slice(0,3),0,...c.slice(3),0,.02,h,1,R.tag(0,'hard',1)],i*16);
  world.curveStations.set([1,i===2?1:0,i===1?1:2,2,1,0,0],i*7);
}
for(const w of [world,{anim:{rig:{}}},{anim:{bones:[1]}},{reconstructionPose:{}}])assert.equal(M.posedParts(w),L.posedParts(w));
for(const ortho of [true,false])for(const focal of [3,13,40,70,150]){
  const camera={view:[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],near:.1,ortho,focal};
  const options={data:world.data,keep:()=>true};
  const run=api=>{
    const measured=api.measureGroup(world,camera,options)(group,options.keep,100,100);
    assert.ok(measured);
    let decisions;
    const {hidden,opacity,codes,stats}=api.coverageFrame(world,camera,{...options,report:x=>{decisions=x;}});
    return {measured,hidden:[...hidden],opacity:[...opacity],codes:[...codes],stats,decisions};
  };
  near(run(L),run(M),'coverage');
  options.protectedLOD={format:'ink-studio/protected-lod-guard',version:1,
    holds:[{object:'rope',part:'end',transition:'strand',features:['knot']}]};
  near(run(L),run(M),'protected coverage');
}
report();
