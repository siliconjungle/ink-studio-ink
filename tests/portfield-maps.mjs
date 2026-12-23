import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as maps} from '../build/portfield/maps.mjs';
import {functions as mapped} from '../build/portfield/mapped.mjs';
import {installMaps} from '../web/portfield-maps.mjs';
const {near,report}=suite('portfield-maps');
const api={},ref=original.KIT.procedural.coordinateTransforms;
installMaps({ink:k=>({portfield_maps:maps,portfield_mapped:mapped})[k],provide:(k,f)=>api[k.split('.').at(-1)]=f});
const sample=[[0,0],[1,0],[.25,.73],[1e13,0],[-5,-6],[.01,-.02]];
function compare(a,b){
  for(const key of ['orientation','pole','inversePole'])near(a[key],b[key],key);
  for(const v of sample)for(const key of ['forward','inverse'])near(a[key](...v),b[key](...v),key);
}
const mesh={points:[-1,-1,0,1,-1,2,1,1,2,-1,1,-3],uvs:[0,0,1,0,1,1,0,1],triangles:[0,1,2,2,3,0]};
const rgba=Uint8Array.from({length:24},(_,i)=>i%8===3?0:i*27);
for(const create of [a=>a.mobius(),a=>a.mobius({b:[-.3,.2],c:1}),a=>a.inversion(),
  a=>a.compose(a.inversion({center:[1,2]}),a.mobius({a:[1,2],d:.85})),a=>a.repeat(a.mobius({b:.13,c:.17}),5),
  a=>a.repeat(a.inversion(),64)]){
  const a=create(ref),b=create(api);
  compare(a,b);
  for(const opts of [{},{direction:'inverse',plane:'yz'},{target:'uv',outside:'clamp'},{target:'uv'}])
    near(ref.mesh(mesh,a,opts),api.mesh(mesh,b,opts));
  for(const filter of ['nearest','linear'])for(const source of [{w:3,h:2,rgba},{w:3,h:2,rgb:rgba.slice(0,18),alpha:rgba.slice(0,6)}]){
    const opts={filter,w:7,h:4,background:[3,9,1,4]};
    near(ref.image(source,{...opts,map:a}),api.image(source,{...opts,map:b}));
  }
}
for(const config of [{},{ratio:.7,twist:2.7,angle:.36,depth:11}]){
  const a=ref.droste(config),b=api.droste(config);
  a.levels.forEach(({map,...r},i)=>{
    const {map:q,...s}=b.levels[i];near(r,s);compare(map,q);
  });
  for(const v of sample){near(a.resolve(...v),b.resolve(...v));near(a.pullback(...v),b.pullback(...v));}
}
for(const bad of [a=>a.mobius({a:0}),a=>a.inversion({radius:0}),a=>a.compose({}),a=>a.repeat(a.mobius(),-1),
  a=>a.droste({depth:17}),a=>a.mesh({},a.mobius()),a=>a.image({})]){
  assert.throws(()=>bad(ref),e=>{assert.throws(()=>bad(api),{name:e.name,message:e.message});return true;});
}
report();
