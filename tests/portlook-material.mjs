import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlook/material.mjs';
import {installMaterial} from '../web/portlook-material.mjs';

const {near,report}=suite('look presets, ordered paint and simulation materials');
const load=key=>key.split('.').reduce((v,k)=>v[k],original),methods=new Map();
installMaterial({ink:k=>{assert.equal(k,'portlook_material');return I;},load,provide(path,fn){
  assert.equal(fn.length,load(path).length,path);
  assert(!methods.has(path));
  methods.set(path,fn);
}});
assert.equal(methods.size,10);
const ramp=[1,2,3],core={p:[0,0,0],r:.4},comb=()=>0;
for(const key of ['wax','jelly','glass','fur']){
  const path='KIT.look.'+key;
  for(const o of [undefined,null,{gloss:true,core,glow:ramp,comb,depth:.1,a:0,lay:null,rim:false,k:'k',still:true}]){
    const a=load(path)(ramp,o),b=methods.get(path)(ramp,o);
    assert.equal(b.r,ramp);
    assert.deepEqual(Object.keys(a),Object.keys(b));
    near(a,b,key,0);
  }
}
const mix='KIT.procedural.materials.paintMixer';
function paint(make){
  const calls=[];
  const mixer=make([.1,.3,.5].map((v,i)=>({id:'s'+i,operation:i===1?'erase':'add',
    coverage(x,y){calls.push([this.id,x,y]);return x?v:1;}})));
  assert.throws(()=>mixer.pick(0,0,1));
  return [mixer.sample(1,0),mixer.sample(0,1),...[0,.49,.5,.6,.65,.9].map(x=>mixer.pick(1,2,x)),calls];
}
near(paint(load(mix)),paint(methods.get(mix)),mix,0);
const S=original.SimulationMaterialLayers;
const api=Object.fromEntries([...methods].filter(([k])=>k.startsWith('SimulationMaterialLayers.')).map(([k,v])=>[k.split('.')[1],v]));
const doc={format:S.format,version:1,layers:[
  {id:'first',pigment:'#a46233',relief:-.2,amount:.6,mask:{space:'rest',min:[-1,-1,-1],max:[1,1,1],feather:.4}},
  {id:'second',roughness:.8,sheen:1.2,relief:.2,driver:{source:'time'},mask:{space:'uv',kind:'raster',width:2,height:2,values:[0,40,255,140]}},
  {id:'third',pigment:[.1,.2,.7],relief:1,mask:{space:'uv',min:[.1,.1],max:[.9,.9],feather:.25}}
]};
const a=S.create(doc),b=api.create(doc);
assert.deepEqual(a,b);
assert.equal(api.create(a),a);
for(const time of [-1,0,.32,1,2]){
  const session=original.LookInputs.session(time);
  const u=S.resolve(a,session),v=api.resolve(b,session);
  near(u,v,'resolve',0);
  function frame(lib,p){
    const receipts=[],row={simulation:p,materialId:3};
    const map=lib.frame([{sceneMeshId:'x',semanticMipmaps:[row,row]}],{time,report:r=>receipts.push(r)});
    return [map.size,map.get(p),receipts];
  }
  near(frame(S,a),frame(api,b),'frame',0);
  for(const xy of [[0,0],[.2,.5],[.3,.72],[1,1],[1.1,.3]]){
    const rest=[xy[0],xy[1],.9],base={color:[.3,.4,.8],roughness:.55,sheen:.3};
    near(S.apply(a,u,xy,rest,base),api.apply(b,v,xy,rest,base),'apply',0);
    const minimal={color:base.color};
    assert.deepEqual(api.apply(b,v,xy,rest,minimal),S.apply(a,u,xy,rest,minimal));
    const d=[[.2,.1],[0,.3,.2]];
    near(S.slope(a,u,xy,rest,...d),api.slope(b,v,xy,rest,...d),'slope',0);
  }
  a.bitmap[0]=b.bitmap[0]=180;
}
for(const f of [s=>s.create({}),s=>s.resolve({}),s=>s.create({...doc,layers:[doc.layers[0],doc.layers[0]]})])
  assert.throws(()=>f(S),e=>{assert.throws(()=>f(api),{message:e.message});return true;});
report();
