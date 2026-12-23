import {createRequire} from 'node:module';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/material.mjs';
import {installMaterial} from '../web/portworld-material.mjs';

const require=createRequire(import.meta.url);
const cli=name=>require('ink-studio/cli/'+name+'.js');
const reference={...cli('material-fonts'),...cli('material-bitmaps'),...cli('material-vectors')};
const {near,report}=suite('portworld-material');
const methods=new Map(),tested=new Set();
let installing=true;
installMaterial({ink:key=>{
  assert.equal(key,'portworld_material');
  return new Proxy({...I},{get(obj,key){assert(!installing);return obj[key]}});
},load:path=>{
  assert(!installing);
  if(path==='KIT')return original.KIT;
  assert.equal(path,'studio.openMaterialGraph');
  return cli('material-graph').openMaterialGraph;
},provide(path,method,opts){
  const name=path.slice('studio.'.length);
  assert.equal(typeof reference[name],'function');
  assert(opts.partial&&!methods.has(name));
  methods.set(name,method);
}});
installing=false;
function compare(name,args,invalid=false){
  tested.add(name);
  const before=JSON.stringify(args);
  let expected;
  try{expected=reference[name](...args)}catch(error){
    if(!invalid)throw error;
    assert.throws(()=>methods.get(name)(...args),{name:error.name,message:error.message});
    return;
  }
  const actual=methods.get(name)(...args);
  assert.deepEqual(Object.keys(actual),Object.keys(expected));
  near(expected,actual,name,0);
  assert.equal(JSON.stringify(args),before);
  return actual;
}
// A one-glyph face with an empty outline and a Unicode format-12 map.
function font(){
  const tables=['head','hhea','maxp','loca','glyf','hmtx','cmap'];
  const bytes=Buffer.alloc(128+64*tables.length);
  bytes.writeUInt32BE(65536);bytes.writeUInt16BE(tables.length,4);
  const offsets={};
  for(const [i,key] of tables.entries()){
    const offset=12+16*i;
    bytes.write(key,offset);
    offsets[key]=128+64*i;
    bytes.writeUInt32BE(offsets[key],offset+8);
    bytes.writeUInt32BE(64,offset+12);
  }
  bytes.writeUInt16BE(1024,offsets.head+18);
  bytes.writeInt16BE(800,offsets.hhea+4);
  bytes.writeInt16BE(-224,offsets.hhea+6);
  bytes.writeUInt16BE(1,offsets.hhea+34);
  bytes.writeUInt16BE(1,offsets.maxp+4);
  bytes.writeUInt16BE(1,offsets.cmap+2);
  bytes.writeUInt32BE(12,offsets.cmap+8);
  bytes.writeUInt16BE(12,offsets.cmap+12);
  bytes.writeUInt32BE(16,offsets.cmap+16);
  return bytes.toString('base64');
}
const bitmap={format:'bitmap',source:{base64:cli('png').encode(1,1,new Uint8Array([200,100,50])).toString('base64'),encoding:'png'}};
const vector={format:'svg',document:require('ink-studio/src/vector-resources.js').parse(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 12 8"><rect width="4" height="5"/></svg>')};
const graph={format:'ink-studio/material-graph',version:1,id:'example',graph:{nodes:{},links:{},outputs:{}}};
for(const [family,definition] of Object.entries({Font:{format:'ttf',family:'Example',data:font()},Bitmap:bitmap,Vector:vector})){
  const describe='describeMaterial'+family,edit='editMaterial'+family;
  const id='face-1',document={...graph,resources:{[id]:{definition,label:'test'}}};
  compare(describe,[document,id]);
  compare(describe,[document,'missing'],true);
  compare(describe,[null,id],true);
  for(const request of [null,{}, {kind:'replace',id,extra:1},{kind:'link',id:'constructor'},
    {kind:'link',id:'_bad'},{kind:'link',id,label:false},{kind:'link',id},{kind:'reimport',id}])
    compare(edit,[document,request],true);
  if(family==='Bitmap'){
    compare(edit,[graph,{kind:'link',id,definition}]);
    compare(edit,[document,{kind:'edit',id,label:'updated'}]);
    compare(edit,[document,{kind:'replace',id,member:bitmap.source}]);
  }else{
    compare(edit,[document,{kind:'replace',id,definition}]);
    compare(edit,[document,{kind:'embed',id}]);
    if(family==='Vector')compare(edit,[document,{kind:'edit',id,edits:[]}]);
  }
}
assert.equal(methods.size,tested.size);
console.log('Compared studio material paths',tested.size,'partial',tested.size);
report();
