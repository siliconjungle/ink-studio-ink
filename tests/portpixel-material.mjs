import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portpixel/material.mjs';
import {installMaterials} from '../web/portpixel-material.mjs';
const {near,report,number,random}=suite('pixel materials');
const lookup=path=>path.split('.').reduce((v,k)=>v[k],original);
const api={},seen=new Set();
installMaterials({ink:key=>{assert.equal(key,'portpixel_material');return I;},original:lookup,load:lookup,
  provide(path,fn){assert.equal(typeof lookup(path),'function');api[path.split('.').at(-1)]=fn;}});
const ref=original.KIT.pixel;
function compare(name,run){
  const expected=run(ref[name]),actual=run(api[name]);
  near(expected,actual,name,0);seen.add(name);
}
const call=(name,...args)=>compare(name,f=>f(...args));
for(const options of [{},{sun:[0,0,0],mix:0,seed:11},{sun:[-.3,.7,.2],cluster:2,sunK:0,tier:-9}]){
  for(const name of ['leafSpec','needlesSpec'])compare(name,f=>{
    const a=f(options);assert.equal(f({...options}),a);return a;
  });
}
const sprite={w:1,h:2,cells:[8,7]},edge={up:[sprite],side:[],down:[sprite]};
assert.equal(I.edge_key(0xffffffff,1),I.edge_key(0xffffffff,1));
assert.notEqual(I.edge_key(0xffffffff,1),I.edge_key(0xffffffff,2));
compare('withEdge',f=>{
  const spec={kind:'plain',o:{},edge:0};
  for(const mp of [undefined,null,{},false,{edge:0}])assert.equal(f(spec,mp),spec);
  const first=f(spec,{edge});
  assert.equal(first.edge,edge);assert.equal(first.o,spec.o);
  assert.equal(f(spec,{edge}),first);
  assert.notEqual(f({...spec},{edge}),first);
  assert.notEqual(f(spec,{edge:{...edge}}),first);
  return [first,f(null,{edge}),f(spec,{edge:'custom'})];
});
call('edge',{r:[2,3]},{up:sprite,share:0});
call('edge',{pat:{kind:'rock'}},{up:'grass',seed:19,down:'ivy'});
assert.throws(()=>api.edge({},{up:{w:8,cells:[]}}),/sprite/);
call('edgeTable',{});call('edgeTable',{pats:[{edge},{edge},{edge:{up:Array(65).fill(sprite)}}]});
const kinds=['masonry','planks','tiles','thatch','lawn','leaves','rock','water','needles','turf','unknown'];
const pats=kinds.map(kind=>({kind,o:{flowers:[[2,3],[1,0,2],[1,2,3]],sun:[0,1,0],along:'z',marks:0}}));
call('gpu',{pats,ramps:[[],[1,2,3,4,5,6,7,8,9]],rampOff:[true,false]});call('gpu',{});
const count=193,pix=new Float32Array(count*8),data=new Float32Array(count*16);
for(let i=0;i<count;i++){
  pix.set([i%3,2,1,0,1,0],i*8);
  data.set([number(.6),number(.3),number(.7)],i*16);
}
for(const input of [{},{_anchors:false},{count,pix,data,pats:[{edge}]}])compare('anchors',f=>{
  const world={...input},out=f(world);assert.equal(out,f(world));assert.equal(world._anchors,out);return out;
});
const snapshot={...ref.VIEW},cell={...ref.CELL};
const probes=Array.from({length:90},(_,i)=>[number(),number(),number(),number(),random(),number(),number(),false,
  i%2?.04:.23,i%4?[3,4,7]:null,i%3?[0,1,0]:null]);
try{
  for(const on of [false,true])for(const ortho of [false,true]){
    Object.assign(ref.VIEW,{on,ortho,fp:.09,x:2,y:1,W:5,H:4,e:[0,0,3]});
    for(const options of [{r:[1,2,3]},{r:[2,4,6,8],marks:1,cluster:2,sun:[0,1,0],px:.12}]){
      compare('leaves',f=>{
        const material=f(options);
        assert.equal(material.pat.o,options);
        return probes.map(args=>[material.cellAt(...args),material.tex(...args),{...ref.CELL}]);
      });
    }
  }
}finally{Object.assign(ref.VIEW,snapshot);Object.assign(ref.CELL,cell);}
assert.equal(seen.size,Object.keys(api).length);report();
