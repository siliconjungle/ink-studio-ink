import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/sheets.mjs';
import {installSheets} from '../web/portauthor.mjs';

const {near,report}=suite('authoring image sheets and tile collections');
const {tilesets,tilesetCollections}=original.KIT.authoring;
const api={},checked=new Set();
const {freeze,isImmutable}=original.KIT.procedural.data;
installSheets(I,freeze,tilesets,(path,fn,{partial})=>{
  const [,,domain,name]=path.split('.');
  const ref=original.KIT.authoring[domain][name];
  assert.equal(fn.length,ref.length,path);
  assert.equal(partial,!['namedPalette','paletteMetadata','appendSwatch'].includes(name));
  api[name]=(...args)=>{
    let expected;
    try {expected=ref(...args)}
    catch(error){
      assert.throws(()=>fn(...args),{name:error.name,message:error.message},path);
      return;
    }
    const actual=fn(...args);
    assert.equal(isImmutable(actual),isImmutable(expected),name);
    checked.add(name);
    if(['prepareWeighted','prepareSequence','prepare'].includes(name)){
      assert.deepEqual(Object.keys(actual),Object.keys(expected));
      assert.equal(Object.isFrozen(actual),Object.isFrozen(expected));
      return [expected,actual];
    }
    near(expected,actual,path,0);
    return actual;
  };
});
function invoke(pair,name,...args){
  let expected;
  try {expected=pair[0][name](...args)}
  catch(error){
    assert.throws(()=>pair[1][name](...args),{name:error.name,message:error.message});
    return;
  }
  const actual=pair[1][name](...args);
  near(expected,actual,name,0);
  return actual;
}
const scene={id:'market',solids:[{id:'stalls'}],tilesetDefaults:{texelsPerUnit:12}};
const metadata={swatchIds:['brick','plaster','glass'],lockedSwatches:['brick'],
  swatchLabels:{brick:'Brick red'},ramps:[{id:'sunset',swatches:['glass','brick']}]};
const sheet={version:1,encoding:'indexed8',width:4,height:3,data:btoa(String.fromCharCode(0,1,2,2,1,0,1,2,2,1,0,2)),
  palette:[0xa43210,0xeeeecc,0x22bada],alpha:[255,220,15],paletteMetadata:metadata,
  material:{lighting:'unlit',alphaMode:'blend',emissiveGain:1.75},tileSize:{width:2,height:1,paddingX:1}};
const rgba=api.blank({width:6,height:4,background:'#ff88cc50'});
api.blank();
api.blank({width:1,height:1});
api.blank({width:1,height:1,background:'#076b30'});
api.blank({width:3,height:2,background:'red'});
const named=api.namedPalette(sheet);
const exported=api.paletteMetadata(named);
assert.notEqual(exported.ramps,named.ramps);
api.paletteMetadata({swatches:[]});
api.paletteMetadata({swatches:[{id:'base'},{id:'top',locked:true,label:'Top'}]});
api.namedPalette({...sheet,paletteMetadata:{swatchIds:['a','a','b']}});
api.namedPalette({...sheet,paletteMetadata:{...metadata,lockedSwatches:['other']}});
api.namedPalette({...sheet,paletteMetadata:{...metadata,ramps:[{id:'warm',swatches:['brick','brick']}]}});
api.namedPalette({});
api.appendSwatch(metadata);
api.appendSwatch(metadata,'brick');
const stem='r'.repeat(64);
api.appendSwatch({swatchIds:[stem,stem.slice(0,62)+'-2']},stem);
const added=api.register(scene,'masonry',sheet);
const mixed=api.register(added,'window',rgba);
assert.equal(api.register(mixed,'window',rgba),mixed);
api.register(mixed,'window',sheet);
api.register(mixed,'bad key',sheet);
api.prepare();
const pair=api.prepare(mixed.tilesets,mixed.tilesetDefaults);
for(const id of ['window','masonry','unknown']){
  invoke(pair,'grid',id);
  invoke(pair,'source',id);
  const texture={tileset:id};
  const decoded=invoke(pair,'resolve',texture);
  assert.equal(decoded,invoke(pair,'resolve',texture));
}
invoke(pair,'grid');
invoke(pair,'resolve',{texture:'window'});
invoke(pair,'resolve',{tileset:'window',repeat:true});
for(const change of [{width:0},{data:'%%%='},{palette:[1]},{alpha:[-1]},{material:{alphaCutoff:2}},
  {tileSize:{width:5,height:1}},{material:{emissiveGain:65}},{tileSize:{width:2,height:2,offsetX:3}}])
  api.prepare({bad:{...sheet,...change}});
for(const key of ['window','masonry']){
  api.extract(mixed,key,'crop',{x:1,y:1,width:2,height:2});
  api.extract(mixed,key,key,{x:0,y:0,width:2,height:1});
  api.extract(mixed,key,'crop',{x:4,y:1,width:5,height:1});
  api.gridPatch(mixed,key,{width:1,height:1});
  api.gridPatch(mixed,key,null);
}
api.gridPatch(mixed,undefined,{width:2,height:1,offsetX:1});
api.gridPatch(mixed,'absent',null);
const pick=(tileset,x)=>({format:'ink-studio/tileset-selection',version:1,tileset,x,y:0,width:2,height:1});
const request={id:'facade',entries:[
  {id:'window',weight:5e307,selection:pick('window',1)},
  {id:'arch',weight:0,selection:pick('masonry',2)},
  {id:'wall',weight:1e308,selection:pick('masonry',0)}
],sequence:['window','arch','wall','wall'],orientations:[{}, {rotation:90},{flipY:true}]};
const collection=api.create(mixed,request);
api.inspect(mixed,collection);
api.create(mixed,{...request,orientations:[{},{rotation:180,flipX:true,flipY:true}]});
api.create(mixed,{...request,sequence:['missing']});
api.create(mixed,{...request,entries:[request.entries[1]]});
api.create(mixed,{...request,entries:[request.entries[0],request.entries[0]]});
api.create(mixed,{...request,entries:[{...request.entries[0],weight:-1}]});
api.sample(mixed,collection);
api.play(mixed,collection);
api.prepareWeighted(mixed,collection);
api.prepareSequence(mixed,collection);
const plain=api.create(mixed,{...request,orientations:undefined});
api.play(mixed,plain);
invoke(api.prepareSequence(mixed,plain),'at',0);
for(const seed of [0,-70,Number.MAX_SAFE_INTEGER]){
  const weighted=api.prepareWeighted(mixed,collection,{seed});
  const sequence=api.prepareSequence(mixed,collection,{seed});
  assert.equal(sequence[0].length,sequence[1].length);
  assert.equal(sequence[0].id,sequence[1].id);
  for(const key of ['north/1','south/2','門🪟',' ',null,...Array.from({length:48},(_,i)=>'wall/'+i)]){
    invoke(weighted,'at',key);
    api.sample(mixed,collection,{seed,key});
  }
  for(const step of [0,1,2,6,-1,2.5,Number.MAX_SAFE_INTEGER]){
    invoke(sequence,'at',step);
    api.play(mixed,collection,{seed,step});
  }
}
assert.equal(checked.size,14);
report();
