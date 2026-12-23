import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as layout} from '../build/portfield/layout.mjs';
import {installLayout} from '../web/portfield-layout.mjs';
const ref=original.KIT.procedural.grammar,api={};
const {near,report}=suite('portfield-layout');
installLayout({ink:()=>layout,load:path=>api[path]??path.split('.').reduce((v,k)=>v[k],original),
  provide:(k,f)=>{api[k]=f;api[k.split('.').at(-1)]=f;}});
const scope={id:'test🌱',symbol:'main',bounds:{min:[-2,-1,0],max:[8,4,6]}};
const rules={main:{op:'repeat',axis:'x',pitch:1.25,gap:.1,pinSet:'doors',use:'split'},
  split:{op:'split',axis:'y',parts:[{key:'top',size:.4,use:'emit'},{key:'bottom',weight:3,use:'choice'},{key:'base',use:'socket'}]},
  emit:{op:'emit',role:'block',data:{a:1}},
  choice:{op:'choice',options:[{key:'a',weight:2,use:'group'},{key:'b',use:'socket'}]},
  group:{op:'group',children:[{key:'door',use:{op:'inset',margin:.12,use:'emit'}},{key:'hook',use:'socket'}]},
  socket:{op:'socket',name:'hook',axis:'y',side:'min',at:[.3,.5,.9]},
  subdivide:{op:'proportion',depth:2,use:'emit',seam:'socket',gap:.1}};
const options={seed:-73,pinSets:{doors:[{id:'end',at:6,span:.7},{id:'start',at:2,span:1,use:'group'}]}};
for(const symbol of Object.keys(rules)){
  const args=[{...scope,symbol},rules,options];
  near(ref.expand(...args),api.expand(...args),symbol);
}
for(const axis of ['x','y','z'])for(const mode of ['mirror','radial']){
  const args=[scope,rules,{...options,mode,axis,origin:[1,2,3],
    copies:[{index:1,symbol:'group',turn:.21,offset:[1,-2,3],scale:1.4}]}];
  near(ref.symmetry(...args),api.symmetry(...args),axis);
}
for(const change of [{gap:4},{pitch:1e-7},{pinSet:undefined,pins:[{at:3,span:22,id:'bad'}]}]){
  const args=[scope,{...rules,main:{...rules.main,...change}},options];
  assert.throws(()=>ref.expand(...args),e=>{assert.throws(()=>api.expand(...args),{message:e.message});return true;});
}
report();
