import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {voxelModels} from '../web/geometry-voxels.mjs';
import {makeSculpt} from '../web/geometry-sdf.mjs';
import * as models from '../build/geometry/voxels.mjs';
import * as scatter from '../build/geometry/voxel_samples.mjs';
import {functions as M} from '../build/geometry/metadata.mjs';
import {functions as I} from '../build/geometry/sdf.mjs';

const A=original.KIT.vox,B=voxelModels(models,scatter);
const {vec,near,report}=suite('Voxel text layers, signed fields, live grids and exposed-face sampling');
const key={a:3,b:{r:[4,5]},c:8,ø:12};
const spec={front:['.ab/a.a/a  ',['ab/bø',2],['a.b   ','ba.']],key,mirror:'xo',cell:[.12,.16,.21]};
for(const doc of [spec,{layers:['a/b\nø','...'],key},{front:[['a',.8],['b',-1]],key},
    {front:[]},{layers:[[]]},{layers:['']},{front:['🌊'],key:{'\ud83c':1,'\udf0a':2}}]){
  for(const mirror of ['x','xo',null]){
    const model={...doc,mirror};
    near(A.parse(model),B.parse(model),'parse',0);
    assert.equal(B.parse(model),B.parse(model));
    for(const cell of [undefined,.03,[.3,.1,1]])near(A.size(model,cell),B.size(model,cell),'size',0);
  }
}
for(const doc of [{},{layers:['a']},{front:['a!\t?'],key},{front:['🌊'],key}]){
  let message;
  assert.throws(()=>A.parse(doc),e=>{message=e.message;return true;});
  assert.throws(()=>B.parse(doc),{message});
}
const local=(center,radius,sd,sample,mat,settings)=>({center,radius,sd,sample,mat,settings});
const add=(api,model,o)=>api.add(local,{res:.095},model,o);
function collect(item,rs){
  const values=[];
  item.sample(rs,(...p)=>values.push(p));
  return values;
}
function compare(model,options,expose=false){
  if(expose){A.parse(model);B.parse(model);}
  const a=add(A,model,options),b=add(B,model,options);
  assert.equal(a.length,b.length);
  for(let i=0;i<a.length;i++){
    for(const k of ['center','radius','mat','settings'])near(a[i][k],b[i][k],k,0);
    for(const rs of [.066,.14])near(collect(a[i],rs),collect(b[i],rs),'samples',0);
  }
  const sites=[[0,0,0],[1,1,1],[0,-.08,.105],...Array.from({length:160},()=>vec(3,.38))];
  for(const p of sites)for(let i=0;i<a.length;i++)near(a[i].sd(...p),b[i].sd(...p),'distance',0);
}
compare({...spec},{yaw:.67,at:[.3,-.1,2.2],res:.04,bump:[.03],g:4});
compare({...spec},{ax:[[0,1,0],[-1,0,0],[0,0,1]],at:[1,2,3],hard:true,round:.9,ghost:true});
compare({layers:['aa/ab'],key},{anchor:'centre',at:[1,2,3],reach:.6,cell:.2},true);
compare({...spec,hard:true},{round:-.2,tag:'robot',neg:true},true);
compare({layers:[['aaaaa/ab.aa/a.a.b/a.aaa',4]],key,mirror:'x'},null);
compare({layers:[['aa',0]],key},null);

function change(api){
  const doc={front:['a.b/aba'],key},result=api.parse(doc);
  const [a,b]=add(api,doc,{});
  const before=a.sd(-.1,.05,0);
  result.grid.fill(2);
  const cached=a.sd(-.1,.05,0),after=b.sd(-.1,.04,0);
  const points=[];
  b.sample(.09,(...p)=>{points.push(p);result.grid[2]=0;});
  return {before,cached,after,points};
}
near(change(A),change(B),'live grid',0);
function exposeDuringCallback(api){
  const doc={...spec},points=[];
  const [item]=add(api,doc,{});
  item.sample(.035,(...p)=>{
    points.push(p);
    if(points.length===2)api.parse(doc).grid.fill(2);
  });
  return points;
}
near(exposeDuringCallback(A),exposeDuringCallback(B),'grid exposed during scatter',0);
function sequence(api){
  const [a,b]=add(api,{...spec},{});
  const samples=[];
  assert.throws(()=>a.sample(.03,(...p)=>{samples.push(p);if(samples.length===15)throw Error('stop');}),/stop/);
  let nested;
  b.sample(.075,(...p)=>{
    samples.push(p);
    if(!nested)nested=collect(a,.18);
  });
  return [samples,nested,collect(a,.08)];
}
near(sequence(A),sequence(B),'interleaved scatter',0);

function scene(create,ghost){
  const positive=[],S=create(original.makeBuilder(84),{positive,measureBounds:true});
  const solids=S.vox({...spec},{yaw:.4,ghost,tag:'owl',res:.14,at:[1,0,-.25]});
  const points=[];
  for(const solid of solids)solid.sample((...p)=>points.push(p));
  S.ready();
  return {positive:positive.length,points,distance:S.sdf(.95,.1,-.2),
    metadata:solids.map(p=>[p.bc,p.br,p.tag,p.res,S.geometryBound(p),p.sourceLocal([1,.1,0])])};
}
const build=makeSculpt(I,M,{},original.makeSculpt,null,B);
for(const ghost of [false,true])near(scene(original.makeSculpt,ghost),scene(build,ghost),'sculpt',0);
report();
