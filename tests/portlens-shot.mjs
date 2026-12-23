import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as portlens_shot} from '../build/portlens/shot.mjs';
import {functions as portlens_lightmath} from '../build/portlens/lightmath.mjs';
import {functions as portlens_quality} from '../build/portlens/quality.mjs';
import {installShot,installQuality} from '../web/portlens.mjs';
const {near,report}=suite('Shot lighting rigs and relight rows');
const api={},shadow={},ref=original.KIT.shotLighting;
const load=p=>p==='KIT.shadowArt'?shadow:p.split('.').reduce((o,k)=>o[k],original);
const ink=k=>({portlens_shot,portlens_lightmath,portlens_quality})[k];
installQuality({ink,load,provide(path,fn){if(path.startsWith('KIT.shadowArt.'))shadow[path.split('.').at(-1)]=fn;}});
installShot({ink,load,provide(path,fn,{partial}){
  const key=path.split('.').at(-1);assert.equal(partial,!['shade','needsCasters'].includes(key));api[key]=fn;
}});
const select={object:'ball'},emitter={at:[0,0,2],normal:[0,0,-1],size:[2,1],sampleGrid:3,shadows:false};
const count=16,world={count,data:new Float32Array(16*count),opticalSplats:new Float32Array(count*12),
  renderMetadata:{targetIds:Uint16Array.from({length:count},(_,i)=>i%2+1),targets:[null,select,{object:'floor'}]}};
for(let i=0;i<count;i++)world.data.set([0,0,0,i===3?.5:1,0,0,0,i%3?0xff8012:0,0,0,0,i===8?256:0],16*i);
world.opticalSplats[12*6+3]=1;
const negativeFill={at:t=>[0,t,1],radius:4,strength:t=>t*.5};
const rig={key:{...emitter,receive:{include:[select]}},fill:emitter,negativeFill,exposureEV:.7,bounceEV:-.6,
  channels:{key:{tint:'#bbeeff',gain:.75,stops:[[0,0],[1,.8],[2,1]]},shadow:{stops:[[0,0],[1,1]]},
    sky:false,bounce:{gain:1.5}},shadeNormals:[{select,normal:[.21,.64,1],strength:.5}],
  shadowBands:[{select,bias:.11,steps:5}],spill:[{id:'lamp',bounds:{min:[-1,-1,-1],max:[1,1,1],feather:.1}}]};
function run(p){
  const result=[];
  for(const raw of [undefined,false,{},rig,{exposureEV:-2},{negativeFill},{key:{...emitter,shadows:true}}]){
    const plan=p.frame(raw,true,.5),bound=p.bind(plan,world);
    result.push(p.needsCasters(raw),p.frame(raw,false,0),p.prepare(false),plan?.exposure,plan?.bounceScale);
    if(!plan)continue;
    for(const [name,curve] of Object.entries(plan.art?.curves??{}))result.push(curve(name==='shadow'?.25:[.3,.1,.2]));
    for(const row of [-1,0,1,select]){
      const out=[0,0,0];
      result.push(bound.receives(row),bound.sample(row,[0,0,0],[0,0,1],out),out);
    }
    const sample=i=>({normal:i===4?null:[0,0,1],position:()=>[i*.05,.1,0]});
    const reuse=new Float32Array(count*4),base=new Float32Array(count*4).fill(.8);
    result.push(p.rows(world,plan,sample),p.rows(world,plan,sample,base,reuse));
  }
  for(const rgb of [[0,1,-.5],[.001,.04,.5],[.5,.3,2]])result.push(p.shade(rgb,[.5,1.2,.6]));
  return result;
}
near(run(ref),run(api),'shot',0);
for(const [key,args] of [['prepare',[{key:{id:'bad'}}]],['frame',[{negativeFill:{at:[1,2]}},true,.5]],
  ['shade',[[NaN,0,0],[1,1,1]]],['prepare',[{channels:{shadow:{}}}]]]){
  assert.throws(()=>ref[key](...args),error=>{
    assert.throws(()=>api[key](...args),{name:error.name,message:error.message});return true;
  });
}
report();
