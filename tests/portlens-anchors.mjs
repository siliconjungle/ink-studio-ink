import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portlens/anchors.mjs';
import {installAnchorGeometry} from '../web/portlens.mjs';
const {near,report}=suite('Materialisation chart, point and spatial correspondence');
const ref=original.KIT.materialisation,api={},load=p=>p.split('.').reduce((o,k)=>o[k],original);
installAnchorGeometry({load,ink:k=>{assert.equal(k,'portlens_anchors');return I;},provide(path,fn,{partial}){
  assert(partial);api[path.split('.').at(-1)]=fn;
}});
const seeds=[[.5,.2],[.1,.87],[0,0],[1,1]];
const carrier=t=>({sample:([x,y])=>({point:[x,t,y],normal:[1,2,x*y]})});
const positions=[[0,0,1],[0,0,1],[1,2,3],[-1,-1,0],{position:[0,1,0],color:'#ab2466',velocity:[1,2,0]}];
const pose=(out,t,i)=>{out.position[1]+=i*t;};
function run(provider,correspondence){
  const a=provider.points(positions,{pose,size:.06,color:[0,1,.5]}),b=provider.chart(carrier,seeds,{size:.1,thin:.01});
  const c=provider.chart({points:true,uvs:true,sample:(x,y)=>({p:[x,y,0],n:[0,0,1]})},seeds);
  const rows=[];
  for(const p of [a,b,c]){
    assert(ref.anchors.is(p));
    for(const t of [0,1,.2])for(let i=0;i<p.count;i++)rows.push(p.sample(i,t));
  }
  for(const mapping of [[0,1,2,3,0],'index','spatial','transport'])
    rows.push(correspondence(a,b,{mapping,links:2},.7));
  return rows;
}
near(run(ref.anchors,ref.correspondence),run(api,api.correspondence),'anchors',0);
for(const [name,args] of [['points',[[]]],['chart',[carrier,[[0]]]],['correspondence',[{count:4},{count:2},{links:0}]]]){
  const fn=ref.anchors[name]??ref[name];
  assert.throws(()=>fn(...args),e=>{
    assert.throws(()=>api[name](...args),{name:e.name,message:e.message});return true;
  });
}
report();
