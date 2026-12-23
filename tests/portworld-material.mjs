import {createRequire} from 'node:module';
import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portworld/material.mjs';
import {installMaterial} from '../web/portworld-material.mjs';

const require=createRequire(import.meta.url);
const cli=name=>require('ink-studio/cli/'+name+'.js');
const reference={...cli('material-fonts'),...cli('material-bitmaps'),...cli('material-vectors'),
  ...cli('material-parameters'),...cli('material-presets'),...cli('material-subgraphs'),
  ...cli('graph-catalog'),...cli('graph-diff'),...cli('graph-host')};
const {near,report}=suite('portworld-material');
const methods=new Map(),tested=new Set();
let installing=true;
installMaterial({ink:key=>{
  assert.equal(key,'portworld_material');
  return new Proxy({...I},{get(obj,key){assert(!installing);return obj[key]}});
},load:path=>{
  assert(!installing);
  if(path.startsWith('KIT'))return path.split('.').reduce((o,k)=>o[k],original);
  if(path==='studio.createGraphProject')return cli('graph-project').createGraphProject;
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
  const snapshot=()=>JSON.stringify(args,(key,value)=>key==='kit'?undefined:value);
  const before=snapshot();
  let expected;
  try{expected=reference[name](...args)}catch(error){
    if(!invalid)throw error;
    assert.throws(()=>methods.get(name)(...args),{name:error.name,message:error.message});
    return;
  }
  const actual=methods.get(name)(...args);
  assert.deepEqual(Object.keys(actual),Object.keys(expected));
  near(expected,actual,name,0);
  assert.equal(snapshot(),before);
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
const kit={kit:original};
const material={...graph,graph:{...graph.graph,inputs:{size:{definition:{type:'number',default:2}}}}};
const exposed=compare('editMaterialParameters',[material,{kind:'expose',parameters:{size:{label:'Width',min:0,max:100}}},kit]).document;
const changed=compare('editMaterialParameters',[exposed,{kind:'set',instance:'sample',values:{size:0}},kit]).document;
for(const controls of [undefined,['size'],[],['unknown']])
  compare('editMaterialParameters',[changed,{kind:'reset',instance:'sample',controls},kit],controls?.[0]==='unknown');
compare('editMaterialParameters',[material,{kind:'reset',instance:'prototype'},kit],true);
let draft=changed;
for(const edit of [{kind:'save',id:'small',instance:'sample'},{kind:'copy',id:'small',to:'Room'},
  {kind:'rename',id:'Room',label:'Large'},{kind:'save',id:'mid',values:{size:4}},
  {kind:'apply',id:'mid',instance:'sample'}])
  draft=compare('editMaterialPresets',[draft,edit,kit]).document;
const bundle=compare('exportMaterialPresets',[draft,kit]);
compare('editMaterialPresets',[exposed,{kind:'import',bundle},kit]);
compare('editMaterialPresets',[draft,{kind:'import',bundle},kit],true);
for(const ids of [['small','small'],['mid','Room'],[],['none']])
  compare('exportMaterialPresets',[draft,{...kit,ids}],true);
compare('editMaterialSubgraph',[graph,{kind:'reset',unknown:true},kit],true);
compare('editMaterialSubgraph',[graph,{kind:'publish',group:'constructor'},kit],true);
const definition={inputs:{size:{definition:{type:'number',default:1}}},outputs:{result:{}},nodes:{},
  links:{sizeToResult:{from:{input:'size'},to:{output:'result'}}}};
let grouped=compare('editMaterialSubgraph',[graph,{kind:'publish',group:'Box',graph:definition},kit]).document;
for(const edit of [{kind:'insert',group:'Box'},{kind:'override',overrides:{size:3}},{kind:'reset',ports:['size']}])
  grouped=compare('editMaterialSubgraph',[grouped,{node:'item',...edit},kit]).document;
compare('describeGraphNode',['add',kit]);
compare('describeGraphNode',['custom',{...kit,operations:{custom:{inputs:{x:'number'},outputs:{value:'number'},run:({x})=>({value:x})}}}]);
compare('describeGraphNode',['missing',kit],true);
const node=(value)=>({op:'add',inputs:{a:{source:{kind:'input',id:'n'}},b:{source:{kind:'value',value}}},outputs:{value:{type:'number'}}});
const snapshot=value=>({format:'ink-studio/graph-snapshot',version:1,settings:{time:0,seed:1},assets:{},references:{},groups:{},assertions:[],exports:{},
  projectHash:String(value),graph:{inputs:{n:{default:value}},outputs:{result:{kind:'node',id:'sum',port:'value'}},nodes:{sum:node(value)},order:['sum']}});
compare('diffGraphs',[snapshot(0),snapshot(1)]);
compare('diffGraphs',[snapshot(1),snapshot(1)]);
function nested(time){
  const snap=snapshot(time);
  const input={kind:'input',id:'n'};
  const clock={op:'fn.system',inputs:{name:{source:{kind:'value',value:'time'}}},outputs:{value:{type:'number'}}};
  snap.settings.time=time;
  snap.groups.inner={inputs:{n:{}},nodes:{clock},order:['clock'],outputs:{value:{kind:'node',id:'clock',port:'value'}}};
  snap.graph.nodes.sum={...node(time),groupPath:'inner',inputs:{n:{source:input}}};
  snap.graph.outputs['escaped/~']=input;
  snap.assets.large='x'.repeat(2300)+time;
  return {snapshot:()=>snap};
}
const nestedResult=compare('diffGraphs',[nested(0),nested(1)]);
assert(nestedResult.affectedOutputs.some(row=>row.causes.includes('/settings/time')));
assert(nestedResult.changes.find(row=>row.path==='/assets/large').before.sha256);
compare('diffGraphs',[snapshot(1),nested(0)]);
compare('diffGraphs',[nested(1),snapshot(0)]);
compare('diffGraphs',[snapshot(0),{...snapshot(0),graph:{...snapshot(0).graph,order:[]}}],true);
compare('diffGraphs',[null,{}],true);
const hostKey='createGraphHost';
tested.add(hostKey);
const request={format:'ink-studio/host-request',version:1,kind:'device',adapter:'local',type:'json'};
async function capture(create){
  const calls=[];
  const host=create({devices:{local:{read:args=>{calls.push(args);return {ok:1}}}},
    network:{local:{write:args=>{calls.push(args);return {ok:2}}}}},kit);
  const result=await host.exchange(request);
  const ack=await host.exchange({...request,kind:'network',direction:'write',file:'test'},{value:{sample:4}});
  assert.throws(()=>host.request({...request,direction:'write'}),/Invalid device/);
  assert.throws(()=>host.request({...request,direction:'write',kind:'network',file:' '}),/Invalid device/);
  assert.throws(()=>host.requireCodec('none','decode'),/Missing codec/);
  const codec=create({codecs:{sample:{mux:({frames})=>({bytes:Uint8Array.from(frames),extension:'BIN'})}}},kit);
  const encoded=codec.mux('sample',{frames:[1,4,8]});
  return {result,ack,calls,encoded};
}
near(await capture(reference[hostKey]),await capture(methods.get(hostKey)),hostKey,0);
compare(hostKey,[{devices:{invalid:{write(){}}}},kit],true);
assert.equal(methods.size,tested.size);
console.log('Compared studio material paths',tested.size,'partial',tested.size);
report();
