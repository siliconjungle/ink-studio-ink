import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as water} from '../build/portfield/water.mjs';
import {functions as columns} from '../build/portfield/columns.mjs';
import {installWater} from '../web/portfield-water.mjs';
const {near,report}=suite('portfield-water');
const api={},P=original.KIT.procedural,ref=P.waterBodies;
const load=path=>path.split('.').reduce((v,k)=>v[k],original);
installWater({ink:k=>({portfield_water:water,portfield_columns:columns})[k],load:path=>path.includes('waterBodies.')?api[path.split('.').at(-1)]:load(path),original:load,provide:(k,f)=>api[k.split('.').at(-1)]=f});
for(const options of [{},{optical:{}},{tint:[.1,.2,.3],deepTint:[0,.2,1],
  optical:{absorption:1.1,scattering:2.7,scatteringColor:'#0987ac',reflection:.22,depth:{scale:3}}},
  {reflection:{plane:'sea',detail:true,blur:3,proxy:{probe:'sky'}}},
  {sediment:{strength:.5},reflection:{plane:'lake',detail:{distance:[2,5]}}}]){
  near(ref.optics(options),api.optics(options));
  assert.ok(Object.isFrozen(api.optics(options).tint));
}
for(const opts of [{foam:-1},{reflection:{plane:''}},{optical:{absorption:50}},{reflection:{plane:'sea',proxy:{distance:[5,2]}}}])
  assert.throws(()=>ref.optics(opts),e=>{assert.throws(()=>api.optics(opts),{message:e.message});return true;});
const grid=(x,kind='water')=>P.verticalSpans.create({bounds:{min:[x,0,0],max:[x+1,4,1]},
  sample:()=>[{kind,min:1,max:2}]});
const a=grid(0),b=grid(2),dry=grid(5,'solid');
let left,right;
for(const tiles of [[a,dry],[a],[b,a],[a,b],[grid(0)],[],[]]){
  let w1,w2;
  const x=ref.sceneFromSpans(tiles,{previous:left,onWork:w=>w1=w});
  const y=api.sceneFromSpans(tiles,{previous:right,onWork:w=>w2=w});
  assert.equal(x===left,y===right);
  near(w1,w2);near(x.count,y.count);
  near(x.raySegments([.5,3,.5],[0,-1,0],5),y.raySegments([.5,3,.5],[0,-1,0],5));
  left=x;right=y;
}
assert.equal(api.sceneFromSpans([],{previous:left}),left);
const bounds={min:[-.3,-2],max:[1.1,3]};
function build(src,id,dry){
  return src.create({id,bounds,resolution:[4,6],sample:(x,z)=>dry||x+z<0?null:
    {bed:-1.2,surface:1+.1*x,current:[.07,-.12]}});
}
function compareBody(a,b){
  near(a.bounds,b.bounds);near(a.shoreline(),b.shoreline());
  near(a.particles({seed:-32,count:15}),b.particles({seed:-32,count:15}));
  for(const p of [[.25,.5],[-.5,1],[1.1,0],[.5,-1.5],[.1,2]])near(a.columnAt(...p),b.columnAt(...p));
}
for(const dry of [true,false])compareBody(build(ref,'pool🫧',dry),build(api,'pool🫧',dry));
const snap={width:3,height:2,bounds,sample:(x,z)=>({bed:0,depth:x,level:.3,velocity:[x,z]})};
compareBody(ref.fromShallowWater(snap,{id:'snap'}),api.fromShallowWater(snap,{id:'snap'}));
function combined(src){
  const x=src.scene([build(src,'a',false),build(src,'empty',true)],{airPockets:[{id:'hole',bounds:{min:[0,0,0],max:[1,.5,1]}}]});
  const y=src.scene([src.create({id:'other',bounds:{min:[3,3],max:[4,4]},sample:()=>({bed:0,surface:2})})]);
  assert.equal(src.combine(null,x),x);
  return src.combine(x,y);
}
const l=combined(ref),r=combined(api);
near(l.count,r.count);near(l.pack(),r.pack());near(l.changesFrom(),r.changesFrom());
near(l.raySegments([.5,5,.5],[0,-1,0],10),r.raySegments([.5,5,.5],[0,-1,0],10));
assert.throws(()=>api.scene([build(api,'a',false),build(api,'b',false)]),/overlap/);
const stacked=P.verticalSpans.create({bounds:{min:[0,0,0],max:[1,5,1]},sample:()=>[
  {kind:'water',min:0,max:1},{kind:'water',min:1,max:2,id:'deep',current:[1,0,0]},
  {kind:'air',min:2,max:3,id:'bubble'},{kind:'water',min:3,max:4,id:'deep'}]});
for(const g of [a,dry,stacked]){
  const left=ref.fromSpans(g,{id:'lake'}),right=api.fromSpans(g,{id:'lake'});
  near(left.bounds,right.bounds);
  for(const [i,v] of left.media.entries())for(const y of [-1,0,.5,1,1.5,2,2.5,3,4.5,5]){
    const w=right.media[i],p=[.5,y,.5];
    near(v.sdf(...p),w.sdf(...p));
    if(v.kind==='water'&&g.at(...p)){
      near(v.surfaceAt(...p),w.surfaceAt(...p));near(v.current(...p),w.current(...p));
    }
  }
}
report();
