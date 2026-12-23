import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portcolor/pbr.mjs';
import {tables} from '../web/portcolor-pbr.mjs';
const {near,report}=suite('pbr-tables'),before=original.KIT.pbr,after=tables(I);
const plan=before.prepare({materials:{a:{},b:{baseColor:'#eb6040',metalness:.7}},lights:[{direction:[1,2,3]}],
  projections:[{origin:[0,0,1],u:[0,1,0],v:[1,0,0],channels:{emission:'#123456'}},
    {origin:[2,3,1],u:[0,2,0],v:[0,1,3],channels:{baseColor:'#aaaaaa'}}]});
for(const interpolation of [null,'linear','smooth','step','other']){
  if(interpolation){
    const ramp={interpolation,positions:[0,.3,1],tint:t=>[t,1-t,.2]};
    Object.assign(plan.materials[0],{diffuseRamp:ramp,highlightRamp:{...ramp,amount:t=>t*.2},
      readBand:{pack(rows){const n=rows.length;rows.push(3,4,5,6);return n;}}});
    plan.materials[1].highlightRamp=ramp;
  }
  near(before.rampTable(plan),after.rampTable(plan),'rampTable',0);
  for(const ramps of [undefined,{indices:[[0,7],[3,1]]}]){
    const out=after.uniforms(plan,ramps);
    near(before.uniforms(plan,ramps),out,'uniforms',0);
    assert.equal(out.u_pbrGround,plan.environment.ground);
  }
}
const depth={map:new Float32Array([2,7,1,Infinity,3]),right:[0,1,0],up:[1,0,0],minU:-1,minV:-2,
  width:5,height:1,texel:.1,filter:1,bias:.013};
const curveDepth=new Map([[1,[{range:[1,2],opacity:.5},{range:[2,4],opacity:1}]],[3,[{range:[.1,.2],opacity:.4}]]]);
for(const shadows of [null,{depths:[]},{depths:[null,depth]},{depths:[depth,null,{...depth,curveDepth},depth],strength:.5,ramp:[1,2]}])
  for(const offset of [0,3,512])near(before.shadows.pack(shadows,offset),after['shadows.pack'](shadows,offset),'shadow',0);
report();
