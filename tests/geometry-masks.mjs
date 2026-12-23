import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {masks} from '../web/geometry-masks.mjs';
import * as compiled from '../build/geometry/masks.mjs';

const {calls,near,number,random,vec,report}=suite('Tapered swept discs, composition and mask ownership');
const P=original.KIT.procedural,A=P.masks,B=masks(compiled,P.data);
const query=()=>vec(2,4);
function checkStroke(a,b){
  assert.deepEqual(Object.keys(a).sort(),Object.keys(b).sort());
  near(a.owner,b.owner,'owner');
  near(a.parameters,b.parameters,'appearance');
  near(a.bounds,b.bounds,'bounds',0);
  assert.ok(Object.isFrozen(b)&&Object.isFrozen(b.parameters.points[0])&&Object.isFrozen(b.bounds));
  const compare=calls(a,b);
  for(const q of a.parameters.points.slice(0,10).concat([[-1e200,1e201],[Number.MAX_VALUE,0]],
    Array.from({length:40},query))){
    compare('distance',q);compare('distance',q,true);compare('radius',q);compare('weight',q);
  }
}
const brush=(id,n,taper,erase=false)=>({
  id,points:Array.from({length:n},(_,i)=>[.05*i,number(3)]),
  width:random()*2+.01,operation:erase?'erase':'add',softness:random()*.2,order:1+Math.floor(4*random()),
  ...(taper?{radii:Array.from({length:n},()=>random()*2+.01)}:{})
});
for(const count of [1,2,8,23,31,32,33,48,64,65,129,521,2097]){
  for(const taper of [true,false]){
    const spec=brush('paint',count,taper);
    if(count>1)spec.points[1]=spec.points[0].slice();
    if(count>5)spec.points[4]=[spec.points[3][0]+1e-10,spec.points[3][1]];
    checkStroke(A.stroke(spec),B.stroke(spec));
    const immutable=P.data.freeze(spec);
    assert.strictEqual(B.stroke(immutable),B.stroke(immutable));
  }
}
for(const size of [0,1,2,3,7,20]){
  const specs=Array.from({length:size},(_,i)=>brush('p'+i,1+i*4,i%3>0,i%3===1));
  const a=A.compose(specs),b=B.compose(specs);
  assert.deepEqual(Object.keys(a).sort(),Object.keys(b).sort());
  near(a.bounds,b.bounds,'composition bounds');
  for(let i=0;i<size;i++)checkStroke(a.strokes[i],b.strokes[i]);
  const compare=calls(a,b);
  for(let i=0;i<53;i++){
    const q=query();
    for(const ceiling of [0,-Infinity,Infinity,-1,.3,number()])compare('distanceAt',...q,ceiling);
    for(const name of ['distance','owner','contains','sample','radius','weight','radiusSmooth'])compare(name,q);
    compare('radiusSmooth',q,random()+.000001);
    compare('visibleDistance','missing',q);
    for(const spec of specs)compare('visibleDistance',spec.id,q);
    const changed=b.sample(q);
    changed.owner='changed';changed.distance=999;
    compare('sample',q);
  }
}
const wide={id:'wide',points:[[1,1],[1,1],[1.1,1],[1.2,1]],radii:[.1,.3,1,.4],softness:0};
const short={id:'short',points:[[1,1]],width:1.5,softness:0,order:1};
const hole={...short,id:'hole',width:1,operation:'erase',order:2};
for(const group of [[wide],[short,hole],[hole,short,wide]]){
  const compare=calls(A.compose(group),B.compose(group));
  for(const q of [[1,1],[1.5,1],[1,.25],[.5,1],[0,0]])for(const fn of ['sample','owner','radius','contains'])compare(fn,q);
}
for(const create of [
  m=>m.stroke(null),m=>m.stroke({...short,points:[[]]}),m=>m.stroke({...short,width:0}),
  m=>m.stroke({...short,order:-1}),m=>m.stroke({...short,radii:[1,2]}),
  m=>m.compose([short,short]),m=>m.compose([short,{...wide,layer:'bg'}]),
  m=>m.compose([]).distanceAt(1,1,NaN),m=>m.compose([]).radiusSmooth([1,2],-1),
  m=>m.compose([wide]).sample([Infinity,0]),m=>m.stroke(wide).radius([1])
]){
  assert.throws(()=>create(A),e=>{assert.throws(()=>create(B),{name:e.name,message:e.message});return true;});
}
report();
