import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portmusic/phrasing.mjs';
import {installPhrasing} from '../web/portmusic-phrasing.mjs';
const {near,report}=suite('articulation performance');
const ref=original.KIT.procedural.musicPhrasing,api={};
installPhrasing(I,(path,fn,options)=>{
  const k=path.split('.').at(-1);
  assert.equal(options.partial,['apply','releases'].includes(k));api[k]=fn;
},path=>path.split('.').reduce((v,k)=>v[k],original));
assert.equal(Object.keys(api).length,4);
const zones=['leg','off','hard'].map(articulation=>({articulation,instrument:'keys',low:0,high:127,velocity:[0,1]}));
const patch={type:'zoned',instruments:{keys:{type:'fm'}},zones,defaultArticulation:'hard'};
const rules=[{when:'attack',level:.8,attackLead:.03,articulation:'hard'},
  {when:'legato',interval:[-3,4],keys:[40,70],velocity:[.25,.95],glide:.05,level:1.25,articulation:'leg',recorded:true},
  {when:'repeat',attackLead:.025,curves:{amplitude:[[0,.4],[1,.9]]}},{when:'release',articulation:'off',level:.4}];
const attempt=fn=>{try{return {value:fn()};}catch(e){return {error:[e.name,e.message]};}};
function compare(k,run){
  const a=attempt(()=>run(ref[k])),b=attempt(()=>run(api[k]));
  near(a,b,k,0);assert.deepEqual(b,a);return b.value;
}
for(const raw of [undefined,null,{}, {rules},{connect:{interval:2.1}},{rules:[{when:'attack',interval:[2,3]}]},
  {rules:[{when:'legato',recorded:true}]},{rules:[...rules,rules.at(-1)]},{rules:[{when:'release'}]}])
  compare('compile',f=>f(raw,patch));
for(const unmatched of ['connect','attack'])for(const fade of [0,.025]){
  const model=api.compile({connect:{unmatched,fade},rules},patch);
  for(const kind of ['attack','legato','repeat','release','invalid'])for(const span of [-4,0,4,5])for(const recorded of [true,false]){
    const result=compare('select',f=>f(model,kind,span,{midi:64,velocity:.25},recorded));
    if(result)assert.ok(model.rules.includes(result));
  }
  for(const percussion of [true,false])for(const silence of [[],[{endTime:.195}]]){
    const notes=[60,60,63,72,72,69,70,66,65,58,57].map((midi,i)=>({midi,velocity:.77,time:i*.1,gate:.093,
      frequency:440*2**((midi-69)/12),voice:i===5?'b':'a',played:i===6||i===7,play:i===3?{glide:0}:{},
      ...(i===8&&{choke:.85}),...(i===10&&{clipLaunch:.996})}));
    const performed=compare('apply',f=>{const rows=structuredClone(notes);f(model,rows,silence,percussion);return rows;});
    assert.ok(performed);
    performed[1].choke=performed[1].time+.001;
    compare('releases',f=>{const rows=structuredClone(performed);f(rows);return rows;});
  }
}
report();
