import assert from 'node:assert/strict';
import {original,suite} from './geometry-reference.mjs';
import {functions as I} from '../build/portauthor/records.mjs';
import {recordServices} from '../web/portauthor-records.mjs';
import {installDocuments} from '../web/portauthor-documents.mjs';

const {near,report}=suite('authoring document lifecycle and projection');
const A=original.KIT.authoring,refs={...A.data,document:A.document,projectDerived:A.projectDerived};
const paths=new Set();
const local=installDocuments(I,A.data,recordServices(I),(path,fn,{partial})=>{
  assert.equal(partial,true);
  assert.equal(fn.length,refs[path.split('.').at(-1)].length,path);
  paths.add(path);
});
assert.equal(paths.size,5);
function compare(label,expected,actual){
  assert.deepEqual(actual,expected,label);
  near(expected,actual,label,0);
}
function capture(fn){
  try{return {value:fn()}}catch(error){return {error:error.name,message:error.message}}
}
const base=A.document();
base.transact('market',doc=>{
  doc.setStyle('brick',{roughness:.7,tint:[.7,.2,.15]});
  doc.create('building',{id:'shop',styleRef:'brick',parameters:{height:4}});
  doc.create('awning',{id:'awning',parent:'shop',parameters:{shade:'blue'}});
  doc.create('sign',{id:'sign',anchor:{host:'awning',surface:'front',uv:[.3,.7]}});
  doc.create('tree',{id:'tree'});
});
const foreign=base.snapshot(),raw=JSON.parse(base.serialize());
for(const item of [raw,foreign,undefined,null,{},'string',Object.freeze({...raw}),A.data.documentView(raw)])
  compare('membership',refs.isDocumentView(item),local.isDocumentView(item));
assert.equal(local.documentView(foreign),foreign);
for(const item of [raw,base.serialize(),null,'{',{}, {...raw,nextId:0}]){
  compare('read',capture(()=>refs.documentView(item)),capture(()=>local.documentView(item)));
}
const sibling=installDocuments(I,A.data,recordServices(I),()=>{});
const localSnapshot=local.document(raw).snapshot();
assert.equal(sibling.documentView(localSnapshot),localSnapshot);
const entity={...raw.entities.tree,id:'oak'};
for(const patch of [undefined,{},null,{removed:['tree','tree']},{removed:['shop']},{removed:['constructor']},
  {removed:[null]},{removed:Array(2)},{metadata:{entities:{}}},{metadata:{seed:2},upserts:{oak:entity}},
  {upserts:{oak:entity},removed:['oak']},{upserts:{tree:{...entity,id:'tree',parent:'sign'}}},
  {upserts:{shop:{...raw.entities.shop,parent:'sign'}}}]){
  const expected=capture(()=>refs.patchDocumentView(foreign,patch));
  const actual=capture(()=>local.patchDocumentView(foreign,patch));
  compare('patch',expected,actual);
  if(actual.value){
    assert.equal(actual.value.entities.sign,foreign.entities.sign);
    assert.equal(local.documentView(actual.value),actual.value);
    assert.ok(local.isDocumentView(actual.value)&&Object.isFrozen(actual.value.entities));
  }
}
const jobs=[{owner:'shop',rule:'doors',specs:[
  {type:'door',key:'east',parameters:{width:1}},
  {type:'door',key:'west',parameters:{width:2}}]}];
const child=A.data.derivedId('shop','doors','east');
function project(api){
  const source=api.documentView(raw);
  const first=api.projectDerived(source,jobs);
  assert.equal(first.entities.tree,source.entities.tree);
  assert.equal(api.projectDerived(first,jobs),first);
  const overrides={...first.entities[child],overrides:{parameters:{height:4}}};
  const patched=api.patchDocumentView(first,{upserts:{[child]:overrides}});
  const second=api.projectDerived(patched,jobs);
  const third=api.projectDerived(second,[{...jobs[0],specs:[]}]);
  assert.ok(api.isDocumentView(third));
  return {first,second,third};
}
compare('projection',project(refs),project(local));
for(const jobsBad of [null,Array(257),[null],[{owner:'missing'}],[{...jobs[0],specs:[{},{}]}],
  [{...jobs[0],specs:[jobs[0].specs[0],jobs[0].specs[0]]}]]){
  compare('projection error',capture(()=>refs.projectDerived(raw,jobsBad)),capture(()=>local.projectDerived(raw,jobsBad)));
}
// A reverse-ordered dependency chain requires multiple discovery sweeps.
function cascade(api){
  const entries=Object.entries(raw.entities).reverse();
  const doc=api.document({...raw,entities:Object.fromEntries(entries)});
  const retired=doc.remove('shop');
  return {retired,snapshot:doc.snapshot()};
}
compare('reverse order',cascade(refs),cascade(local));
async function workflow(api,historyLimit){
  const events=[],travel=[],sessions=[],history=[],saved=new Map(),resolved=[];
  const options={historyLimit,beforeTravel:(before,after)=>travel.push([before.id,after.id]),
    prepareSnapshot:view=>{assert.ok(api.isDocumentView(view));return view}};
  const doc=api.document(raw,options);
  const log=()=>history.push([doc.snapshot(),doc.revision(),doc.history(),doc.pending(),doc.transactionBase()]);
  const storage={getItem:key=>saved.get(key),setItem:(key,value)=>saved.set(key,value)};
  doc.autosave(storage,'market',{backups:2});
  const stop=doc.onSessionChange(()=>sessions.push(doc.revision()));
  doc.onChange(event=>events.push(event));
  doc.onPreview(event=>events.push(event));
  doc.onChange(()=>{throw Error('listener')});
  const detach=doc.beforeCommit((current,event)=>{
    resolved.push(event);
    if(current.get('awning'))current.setEnvironment({sun:{intensity:2}});
  });
  const originalView=doc.snapshot();
  assert.equal(originalView.entities.tree,doc.get('tree'));
  doc.begin('new doors');
  const ids=doc.derive('shop','doors',jobs[0].specs);
  doc.update(ids[0],{parameters:{width:3}});
  const preview=doc.preview();
  assert.equal(preview.entities.tree,originalView.entities.tree);
  assert.equal(api.documentView(preview),preview);
  log();
  doc.commit();
  detach();
  log();
  doc.derive('shop','doors',jobs[0].specs);
  doc.promote(ids[0],{parameters:{height:6}});
  doc.suppress(ids[1]);
  doc.allow('shop','doors','west');
  doc.derive('shop','doors',jobs[0].specs);
  log();
  const issues=[];
  issues.push(capture(()=>doc.allow('shop','doors','east')));
  issues.push(capture(()=>doc.update('tree',{type:'bad'})));
  doc.begin('invalid');
  doc.update('shop',{parent:'sign'});
  issues.push(capture(()=>doc.preview()));
  assert.equal(doc.pending(),false);
  doc.begin('cancel');
  doc.remove('tree');
  doc.cancel();
  log();
  doc.begin('schedule');
  doc.create('flag');
  const scheduled=await doc.scheduleCommit(async draft=>({...draft,environment:{weather:'fog'}}));
  doc.begin('fallback');
  doc.setStyle('cloth',{tint:'#aaa'});
  const fallback=await doc.scheduleCommit(async()=>{throw Error('offline')});
  const removed=doc.remove('shop');
  log();
  doc.undo();
  log();
  doc.redo();
  log();
  doc.flush();
  const backups=doc.backups();
  const other=api.document();
  other.autosave(storage,'market',{backups:2});
  other.recover(backups.at(-1).id);
  stop();
  const exported=doc.exportSession(),copy=api.document(null,{historyLimit}),verified=[];
  copy.restoreSession(exported,(view,flags)=>verified.push([view.id,flags]));
  issues.push(capture(()=>copy.restoreSession({...exported,revision:-1})));
  return {events,travel,sessions,history,resolved,issues,scheduled,fallback,removed,backups,
    listenerErrors:doc.listenerErrors.map(e=>e.message),saved:saved.get('market'),verified,
    exported,restored:copy.exportSession(),recovered:other.snapshot()};
}
for(const limit of [0,2,100])compare('workflow',await workflow(refs,limit),await workflow(local,limit));
for(const options of [{historyLimit:-1},{historyLimit:NaN},{prepareSnapshot:false}])
  compare('options',capture(()=>refs.document(raw,options)),capture(()=>local.document(raw,options)));
report();
