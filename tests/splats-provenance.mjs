import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/splats/provenance.mjs';
import {installProvenance} from '../web/splats-provenance.mjs';

const A=original.SplatProvenance,B={},L=original.KIT.curveSplats.strandLod,M={},guards={};
const {calls,near,report}=suite('Provenance, identity ambiguity, assembly, subsets and LOD remapping');
installProvenance({load:p=>p.split('.').reduce((v,k)=>v[k],original),provide(path,fn){
  assert.equal(typeof path.split('.').reduce((v,k)=>v[k],original),'function');
  (path.startsWith('KIT.curveSplats.')?M:path.startsWith('KIT.protectedLOD.')?guards:B)[path.split('.').at(-1)]=fn;
}},I);
const check=calls(A,B);
for(const id of [null,'','  ','x','x'.repeat(4096),'x'.repeat(4097)])check('validId',id);
for(const part of [undefined,'cap'])for(const mark of [undefined,'x'])for(const castsShadow of [undefined,true,false])
  check('targetKey',{part,mark,castsShadow,entity:'a'});
const records=[{owner:'🌐',surface:'red',target:{part:'wheel'},normal:[0,1,0]},
  {owner:'🌐',surface:'red',target:{part:'wheel'}},{owner:2,material:0},{owner:'2',material:1},{owner:'',material:''},{}];
const renderMetadata=check('fromRecords',records);
check('fromRecords',[]);
const data=Float32Array.from({length:96},(_,i)=>i*.25);
const world={count:6,data,renderMetadata,splatIds:['aa','aa',null,null,'zz',null],
  moving:new Int32Array([0,2]),back:new Int32Array([1,4]),curveLod:[{simplify:[.1,.3],runs:[[0,2],[2,5]]}]};
check('restData',{...world,anim:{base:data.slice()}});
check('restData',{...world,rest:data.slice()});
const a=A.identities(world),b=B.identities(world);
assert.equal(B.identities(world),b);
assert.notEqual(B.identities(world,{fresh:true}),b);
for(let i=0;i<6;i++){
  near(a.idAt(i),b.idAt(i));
  near(a.ambiguous(i),b.ambiguous(i));
  near(a.rowOf(a.idAt(i)),b.rowOf(a.idAt(i)));
}
for(const indices of [[],[5,4,2],[0,1,3],[0,1,2,3,4,5]])check('subset',world,indices);
for(const bad of [[0,0],[1.5],[-1],[6],[null]])assert.throws(()=>B.subset(world,bad),RangeError);
check('join',[world,world]);
const etched={...world,engraving:original.Engraving.layout(6,[true],Uint16Array.from([1,0,1]),
  new Float32Array(9).fill(.25),new Float32Array(18).fill(.125))};
check('join',[etched,world,etched]);
const tagged={...world,pix:new Float32Array(48),surfaceData:new Float32Array(48),surfaces:[{id:'x'}],
  ramps:[[0,1]],pats:['flower'],shadowLod:new Float32Array(36),curveTiming:new Float64Array(48),curveTimePrograms:['time']};
tagged.pix[0]=tagged.pix[2]=tagged.shadowLod[3]=tagged.surfaceData[8]=tagged.curveTiming[16]=1;
check('join',[tagged,tagged]);
const stamp={kind:'dots'},extra={...tagged,pats:[stamp],ramps:[[0,1]],rampOff:[true],
  renderMetadata:{objects:[null,null,'two','two',null],objectIds:Uint32Array.from([1,2,3,4,0,1])}};
check('join',[tagged,extra,extra,{...extra,pats:[{...stamp}]}]);
check('appendStatic',extra,[{id:'named',data:data.slice(0,16),position:[1,2,3],object:'two'},
  {id:'new',data:data.slice(0,16),position:[1,2,3],object:'new'},{id:'new2',from:7,position:[4,5,6]}]);
const guard={format:'ink-studio/protected-lod-guard',version:1,holds:[{object:'rope',part:null,transition:'strand',features:['a','b','a']}]};
const held=guards.prepare(guard);
near(original.KIT.protectedLOD.prepare(guard).features('rope',null,'strand'),held.features('rope',null,'strand'));
assert.strictEqual(guards.active({protectedLOD:guard}),held);
assert.strictEqual(guards.prepare(held),held);
assert.throws(()=>guards.prepare({...guard,holds:[...guard.holds,...guard.holds]}),RangeError);
check('join',[]);
const additions=[{id:'clone',from:0,position:[1,4,2]},{id:'later',from:6,position:[1,1,1]},
  {id:'another',data:data.slice(0,16),position:[0,0,0],object:'named'}];
check('appendStatic',{...world,gaussianHarmonics:{degree:1,dc:new Float32Array(18),sh:new Float32Array(54)}},additions);
const lod=calls(L,M);
for(const setting of [undefined,true,false,{simplify:[0,.1]},{aggregate:{coverage:true}}])lod('prepare',setting);
for(const f of [i=>i+2,i=>i===1?undefined:i,i=>5-i])lod('remap',world.curveLod,f);
report();
