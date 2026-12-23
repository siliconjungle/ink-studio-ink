import assert from 'node:assert/strict';
import {isDeepStrictEqual} from 'node:util';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/paths.mjs';
import {installPaths} from '../web/portauthor-paths.mjs';

const {near,report}=suite('authoring asset registry and project paths');
const K=original.KIT,covered=new Set(),api={};
function compare(ref,fn,label){
  assert.equal(fn.length,ref.length,label);
  return (...args)=>{
    let expected;
    try{expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),{name:error.name,message:error.message},label);
      return;
    }
    const actual=fn(...args);
    covered.add(label);
    if(label==='compile'){
      assert.ok(Object.isFrozen(actual)&&Object.isFrozen(actual.entries)&&actual.entries.every(Object.isFrozen));
      assert.deepEqual(expected.entries,actual.entries);
      return {entries:actual.entries,bind:compare(expected.bind,actual.bind,'bind')};
    }
    near(expected,actual,label,0);
    return actual;
  };
}
const {selector}=installPaths(I,(path,fn)=>{
  const [,,domain,key]=path.split('.');
  api[key]=compare(K.authoring[domain][key],fn,key);
});
const pointer=compare(K.world.data.selector,selector,'selector');
for(const path of ['/parts/roof~1arch/side~0wall','/a~01b/😃','/x~2','/x~','a/b','/','/__proto__',
  ['x',1,'value'],['',1],Array(1),[-1],Array(65).fill('a'),null])pointer(path);
const sha256='7a'.repeat(32),ref={asset:'district/main.01',revision:2};
const rig={...ref,kind:'rig',file:'scenes/roof.JSON',sha256};
const sound={asset:'audio/spring',revision:1,kind:'sound',file:'sounds/main.sound.json',sha256};
const voice={asset:'audio/narrator',revision:1,kind:'voice',file:'a.wav',sha256};
const registry={format:'ink-studio/asset-registry',version:1,entries:[rig,sound,voice]};
const compiled=api.compile(registry);
assert.equal(compiled.bind(ref,'rig'),compiled.entries[0]);
compiled.bind({...ref,sha256},['sound','rig']);
compiled.bind({...ref,revision:3});
compiled.bind(ref,['scene','voice']);
compiled.bind({...ref,sha256:'f'.repeat(64)});
compiled.bind(null);
api.compile({...registry,entries:[{...rig,sha256:undefined}]},{draft:true});
for(const entry of [rig,{...rig,kind:'scene',revision:3},{...voice,file:'a.json'},{...sound,file:'a.json'},
  {...rig,kind:'bad'},{...rig,sha256:undefined},{...rig,asset:'a///b'},null])
  api.compile({...registry,entries:[...registry.entries,entry]});
api.compile(null);
api.compile({...registry,entries:[]});
for(const raw of [ref,{...ref,sha256},null,{},Object.assign(Object.create(null),ref),{asset:1,revision:0},
  {...ref,asset:'a/b/'},{...ref,asset:'case/Ä'},{...ref,asset:'a/'+'x'.repeat(159)},{...ref,revision:1.5},
  {...ref,sha256:'A'.repeat(64)},{...ref,revision:Number.MAX_SAFE_INTEGER}]){
  api.isRef(raw);api.validRef(raw);api.validSlots({rig:raw});api.validSlots({bad:raw});
}
api.key(ref);api.key({});api.validSlots({});
for(const path of ['../tiles/a.png','.','./a//./b','foo/../..','\\bad','/bad','a\\b','c:/a','a\n',' 😆 ','a'.repeat(4097),null]){
  api.localFile(path);
  for(const owner of ['', 'assets/town.json','a/b/c.json'])api.resolvePath(owner,path);
}
const scene={cameraRig:ref,parts:ref,effects:ref,finish:{look:{effectPalettes:ref}},other:{id:5}};
const calls=[];
const resolved=api.visual(scene,'scene',(input,kind)=>{calls.push(kind);return {input,kind}});
assert.deepEqual(calls,['rig','rig','effect','effect','rig','rig','effect','effect']);
assert.equal(resolved.other,scene.other);
api.visual({visual:scene},'world',(_,kind)=>kind);
api.visual(scene,'unknown',()=>null);
api.visual(scene,'scene',()=>{throw Error('cancel')});
const restored=api.restoreScene({...resolved,effects:['changed']},scene,resolved,isDeepStrictEqual);
assert.equal(restored.cameraRig,ref);
assert.deepEqual(restored.effects,['changed']);
const atlas={metadata:{cels:{replacements:[{id:1,images:{a:1,b:2}}],
  transitions:[{frames:[{images:{c:3}},{delay:5}]}],silhouettes:[{frames:[{images:{x:4}}]}]}},images:{y:5}};
const seen=[];
api.mapAtlasImages(atlas,image=>{seen.push(image);return 'new-'+image});
assert.deepEqual(seen,[1,2,3,4,5,1,2,3,4,5]);
api.mapAtlasImages({metadata:{},images:{}},x=>x);
const shared=atlas.metadata.cels.transitions;
const mapped=api.mapAtlasImages({metadata:{cels:{transitions:shared,silhouettes:shared}},images:{}},x=>x+1);
assert.notEqual(mapped.metadata.cels.transitions[0].frames,mapped.metadata.cels.silhouettes[0].frames);
api.mapAtlasImages(atlas,()=>{throw Error('cancel')});
const pack={format:'ink-studio/story-pack',version:1,id:'Market.night',documents:['story.JSON']};
const run={format:'ink-studio/story-run',version:1,id:'run',events:'events.json'};
for(const format of [pack.format,run.format,'pack',null,1,undefined])api.kindOf(format);
const names=count=>Object.fromEntries(Array.from({length:count},(_,i)=>['k'+i,'asset.json']));
const files=count=>Array.from({length:count},(_,i)=>'asset'+i+'.json');
for(const item of [pack,run,{...pack,assetRegistry:'registry.json',assets:{gate:ref},assetPacks:['a.json','b.json']},
  {...pack,documents:[],templates:{rain:'template.json'},media:{bg:'bg.png'},inputs:{team:'team.dat'}},
  {...run,pack:'package.json',recording:'replay.json',revision:2}])
  assert.equal(api.validate(item),item);
for(const patch of [{format:'x'},{id:'1gate'},{id:'x'.repeat(100)},{id:'x'.repeat(101)},
  {id:'__proto__'},{id:'constructor'},{id:'g💡'},{revision:null},{revision:1.2},{revision:'1'},{version:2},
  {inputs:names(257)},{media:{clip:' '}},{inputs:{path:'a'.repeat(4096)}},{inputs:{path:'a'.repeat(4097)}},
  {documents:files(32)},{documents:files(33)},{documents:[]},{documents:['a.json','a.json']},
  {templates:names(33)},{templates:{rain:'template'}},{assetPacks:files(129)},{assetPacks:['a.json','a.json']},
  {assets:{rig:ref}},{assets:{rig:{...ref,revision:0}}},{events:'events.json'},{assetRegistry:null}])
  api.validate({...pack,...patch});
for(const patch of [{events:null},{pack:'x'},{recording:1},{templates:{}},{media:[]},{inputs:{'bad name':'x'}}])
  api.validate({...run,...patch});
api.validate(null);
assert.equal(covered.size,14);
report();
